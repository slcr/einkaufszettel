import CoreData

/// Gleicht eine Liste mit ihrer To-do-Liste in Home Assistant ab, in beide Richtungen.
///
/// Wer geändert hat, zeigt der zuletzt gemeinsame Stand am Artikel (`haSynced`): weicht der Artikel
/// davon ab, hat die App geändert und gewinnt; weicht nur der HA-Eintrag ab, wird er übernommen.
/// Ob ein Eintrag ohne Artikel neu in HA ist oder in der App gelöscht wurde, zeigen die bekannten
/// UIDs der Liste (`haKnownUIDs`).
///
/// iCloud bleibt die Wahrheit: fehlt in Home Assistant auf einmal jeder bekannte Eintrag (Liste
/// geleert, neu angelegt oder aus einer Sicherung zurückgeholt), löscht die App nichts, sondern
/// legt ihre Artikel dort neu an.
struct HAListSync {
    let actions: ShoppingActions
    let client: HAClient

    func run(_ list: ShoppingList) async throws {
        guard let entityID = list.haEntityID else { return }
        let context = actions.context
        var remote = try await client.items(in: entityID)
        // Während der Anfrage kann die Liste gelöscht oder umgehängt worden sein.
        guard list.managedObjectContext != nil, !list.isDeleted, list.haEntityID == entityID else { return }
        // Auch wenn unterwegs ein Aufruf scheitert: was bis dahin feststeht, bleibt.
        defer { context.saveIfNeeded() }

        var known = Set((list.haKnownUIDs ?? "").split(separator: "\n").map(String.init))
        var theirs = Dictionary(remote.map { ($0.uid, $0.state) }, uniquingKeysWith: { first, _ in first })

        let linkedItems = items(of: list).filter { $0.haUID != nil }
        let lost = linkedItems.filter { item in item.haUID.map { theirs[$0] == nil } ?? false }
        if lost.count == linkedItems.count, lost.count(where: { !$0.isDone }) > 1 {
            // Die HA-Liste ist nicht mehr die von vorhin: neu anfangen statt die eigene Liste zu leeren.
            for item in linkedItems {
                item.haUID = nil
                item.haSynced = nil
            }
            known = []
        }

        // 1. Verknüpfte Artikel: Löschen und Ändern in Home Assistant übernehmen.
        for item in items(of: list) where !item.isDeleted {
            guard let uid = item.haUID else { continue }
            let local = HAState(item)
            let unchanged = local == HAState(encoded: item.haSynced)
            guard let remoteState = theirs[uid] else {
                if unchanged {
                    actions.delete(item)
                } else {
                    // In der App geändert, in HA gelöscht: die App gewinnt, der Eintrag entsteht neu.
                    item.haUID = nil
                    item.haSynced = nil
                }
                continue
            }
            if unchanged, remoteState != local { apply(remoteState, to: item) }
        }

        // 2. Einträge ohne Artikel: in der App gelöscht oder neu in Home Assistant.
        var removals: [String] = []
        let linked = Set(items(of: list).compactMap(\.haUID))
        for entry in remote where !linked.contains(entry.uid) {
            if known.contains(entry.uid) {
                removals.append(entry.uid)
            } else if !entry.state.isDone, importEntry(entry, into: list) {
                removals.append(entry.uid)
            }
        }
        context.saveIfNeeded()

        // 3. Was jetzt noch abweicht, bestimmt die App.
        let pushes = items(of: list).compactMap { item -> (item: ListItem, uid: String, old: HAState, new: HAState)? in
            guard let uid = item.haUID, let remoteState = theirs[uid] else { return nil }
            let local = HAState(item)
            guard local != remoteState else {
                remember(local, on: item)
                return nil
            }
            return (item, uid, remoteState, local)
        }
        for push in pushes {
            try await client.update(uid: push.uid, from: push.old, to: push.new, in: entityID)
            if isAlive(push.item) { remember(push.new, on: push.item) }
        }
        for uid in removals {
            try await client.remove(uid: uid, from: entityID)
            theirs[uid] = nil
        }

        // 4. Artikel, die Home Assistant noch nicht kennt.
        let fresh = items(of: list).filter { $0.haUID == nil }.map { (item: $0, state: HAState($0)) }
        if !fresh.isEmpty {
            for entry in fresh {
                try await client.add(HAState(summary: entry.state.summary, description: entry.state.description), to: entityID)
            }
            // Die UIDs vergibt Home Assistant: nachlesen und über den Namen zuordnen.
            remote = try await client.items(in: entityID)
            var taken = Set(items(of: list).compactMap(\.haUID))
            for entry in fresh where isAlive(entry.item) {
                guard let created = remote.first(where: { !taken.contains($0.uid) && $0.state.summary == entry.state.summary })
                else { continue }
                taken.insert(created.uid)
                entry.item.haUID = created.uid
                // Angelegt wird immer offen; ein schon abgehakter Artikel wird gleich nachgezogen.
                try await client.update(uid: created.uid, from: created.state, to: entry.state, in: entityID)
                if isAlive(entry.item) { remember(entry.state, on: entry.item) }
            }
        }

        guard list.managedObjectContext != nil, !list.isDeleted else { return }
        let linkedNow = items(of: list).compactMap(\.haUID).sorted().joined(separator: "\n")
        if list.haKnownUIDs != linkedNow { list.haKnownUIDs = linkedNow }
    }

    // MARK: Intern

    private func items(of list: ShoppingList) -> [ListItem] {
        (list.items ?? []).filter { !$0.isDeleted }
    }

    /// Merkt den gemeinsamen Stand. Nur bei einer Änderung schreiben: jede Zuweisung macht den
    /// Artikel sonst „geändert", und er ginge bei jedem Abgleich erneut nach iCloud.
    private func remember(_ state: HAState, on item: ListItem) {
        let encoded = state.encoded
        if item.haSynced != encoded { item.haSynced = encoded }
    }

    /// Nach einem `await` kann der Artikel gelöscht sein.
    private func isAlive(_ item: ListItem) -> Bool {
        item.managedObjectContext != nil && !item.isDeleted
    }

    /// Home Assistant hat einen verknüpften Eintrag geändert: abgehakt, umbenannt oder die Beschreibung.
    private func apply(_ remote: HAState, to item: ListItem) {
        if remote.isDone != item.isDone { actions.toggleDone(item) }
        let described = HAState.parse(description: remote.description)
        if remote.summary != item.name || described.quantity != Int(item.quantity) || described.note != item.note {
            actions.update(item, name: remote.summary, quantity: described.quantity, note: described.note,
                           categoryID: item.categoryID)
        }
    }

    /// Übernimmt einen Eintrag, den es nur in Home Assistant gibt (angesagt oder dort eingetippt):
    /// „drei Milch" wird 3× Milch aus dem Katalog. Liefert `true`, wenn der Eintrag überzählig ist,
    /// weil der Artikel schon zu einem anderen HA-Eintrag gehört; dort zählt er dann dazu.
    private func importEntry(_ entry: HAItem, into list: ShoppingList) -> Bool {
        let spoken = QuantityParser.parse(entry.state.summary)
        guard !spoken.name.isEmpty else { return false }
        let described = HAState.parse(description: entry.state.description)
        let quantity = spoken.quantity ?? described.quantity
        let candidate = actions.entry(for: spoken.name, in: list)
        guard let existing = actions.item(for: candidate.key, in: list) else {
            let item = actions.add(candidate, to: list, quantity: quantity)
            item.note = described.note
            item.haUID = entry.uid
            return false
        }
        if existing.haUID == nil {
            // Derselbe Artikel, auf beiden Seiten angelegt: verknüpfen. Anzahl und Notiz der App bleiben.
            if existing.isDone { actions.add(candidate, to: list, quantity: quantity) }
            existing.haUID = entry.uid
            return false
        }
        actions.add(candidate, to: list, quantity: quantity)
        return true
    }
}
