import CoreData

/// Etwas, das sich hinzufügen lässt: ein Katalog-Artikel oder ein gelernter Freitext-Artikel.
nonisolated struct Entry: Identifiable, Hashable, Sendable {
    /// Katalog-ID oder `frei:<normalisierter Name>`.
    let key: String
    let name: String
    let catalogID: String?
    let categoryID: String
    /// Nur bei Freitext-Artikeln: das Bild, das die Liste dafür gelernt hat.
    var icon: CustomIcon?

    var id: String { key }
}

/// Ein Freitext-Artikel, der oft genug vorkam, um ein eigenes Katalog-Icon zu verdienen.
nonisolated struct IconCandidate: Identifiable, Hashable, Sendable {
    let key: String
    var name: String
    var categoryID: String
    /// Wie oft er hinzugefügt wurde, über alle Listen.
    var count: Int
    /// Namen der Listen, auf denen er vorkam.
    var lists: [String]
    /// Das Bild, das ihm bisher jemand gegeben hat.
    var icon: CustomIcon?

    var id: String { key }
}

/// Alle Änderungen an Listen und Artikeln und die Vorschläge fürs Hinzufügen.
/// Views (und später Siri, Widget, HA-Abgleich) rufen nur diese Methoden auf; jede speichert selbst.
struct ShoppingActions {
    nonisolated static let defaultListName = "Einkauf"
    static let recentLimit = 30
    /// Ab so vielen Käufen gilt ein Freitext-Artikel als Kandidat für ein Katalog-Icon.
    static let iconCandidateMinimum = 3

    let context: NSManagedObjectContext
    var catalog: Catalog = .bundled
    var now: () -> Date = { Date() }

    // MARK: Listen

    @discardableResult
    func createList(named name: String) -> ShoppingList {
        let lists = (try? context.fetch(NSFetchRequest<ShoppingList>(entityName: "ShoppingList"))) ?? []
        let list = ShoppingList(context: context)
        context.placeInPrivateStore(list)
        list.uuid = UUID()
        list.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        list.createdAt = now()
        list.sortIndex = (lists.map(\.sortIndex).max() ?? -1) + 1
        context.saveIfNeeded()
        return list
    }

    /// Legt „Einkauf" an, falls es noch keine Liste gibt, und liefert die erste Liste.
    @discardableResult
    func ensureDefaultList() -> ShoppingList {
        lists().first ?? createList(named: Self.defaultListName)
    }

    /// Alle Listen in der Reihenfolge der App.
    func lists() -> [ShoppingList] {
        let request = NSFetchRequest<ShoppingList>(entityName: "ShoppingList")
        request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true),
                                   NSSortDescriptor(key: "createdAt", ascending: true)]
        return (try? context.fetch(request)) ?? []
    }

    /// Die Liste, wie sie jetzt im Store steht. Ein festgehaltenes Objekt kann veraltet sein: wird eine
    /// Liste geteilt, löscht der iCloud-Import sie und legt sie mit derselben UUID neu an.
    func list(withID uuid: UUID?) -> ShoppingList? {
        guard let uuid else { return nil }
        let request = NSFetchRequest<ShoppingList>(entityName: "ShoppingList")
        request.predicate = NSPredicate(format: "uuid == %@", uuid as CVarArg)
        return (try? context.fetch(request))?.first { !$0.isDeleted }
    }

    /// Die Liste für das Widget: die dort gewählte, sonst „Einkauf", sonst die erste.
    func list(forWidget uuid: String?) -> ShoppingList? {
        let lists = lists()
        return uuid.flatMap { uuid in lists.first { $0.uuid?.uuidString == uuid } }
            ?? lists.first { $0.name == Self.defaultListName }
            ?? lists.first
    }

    /// Die Artikel, wie das Widget sie zeigt: Offenes in Laufreihenfolge wie in der Liste, Abgehaktes
    /// dahinter. Der Platz ist knapp; so rückt beim Abhaken das Nächste nach.
    func widgetOrder(of list: ShoppingList) -> [ListItem] {
        (list.items ?? []).filter { !$0.isDeleted }.sorted { left, right in
            if left.isDone != right.isDone { return !left.isDone }
            let (leftOrder, rightOrder) = (catalog.order(ofCategory: left.categoryID), catalog.order(ofCategory: right.categoryID))
            if leftOrder != rightOrder { return leftOrder < rightOrder }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    /// Die Liste für einen gesprochenen Artikel: die, auf der er bisher am häufigsten stand.
    /// Kennt ihn keine Liste, ist es „Einkauf" (oder die erste Liste, falls es die nicht gibt).
    func listForVoice(_ text: String) -> ShoppingList {
        let key = catalog.match(text)?.id ?? Catalog.freeTextKey(text)
        let lists = lists()
        let ranked = lists.compactMap { list in learnedStats(in: list)[key].map { (list, $0.score) } }
        if let best = ranked.max(by: { $0.1 < $1.1 }), best.1 > 0 { return best.0 }
        return lists.first { $0.name == Self.defaultListName } ?? ensureDefaultList()
    }

    func rename(_ list: ShoppingList, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        list.name = trimmed
        context.saveIfNeeded()
    }

    func delete(_ list: ShoppingList) {
        context.delete(list)
        context.saveIfNeeded()
    }

    /// Räumt leere Doppelgänger von „Einkauf" weg. Sie entstehen, wenn ein neues Gerät die Liste
    /// anlegt, bevor der erste Abgleich die vorhandene geliefert hat. Gelöscht wird nur, was leer und
    /// nicht geteilt ist; es bleibt immer eine Liste mit dem Namen. Alle Geräte entscheiden gleich:
    /// behalten wird die mit dem meisten Inhalt, dann die älteste.
    @discardableResult
    func removeEmptyDuplicateDefaultLists(isShared: (ShoppingList) -> Bool = { _ in false }) -> Int {
        let request = NSFetchRequest<ShoppingList>(entityName: "ShoppingList")
        request.predicate = NSPredicate(format: "name == %@", Self.defaultListName)
        let candidates = ((try? context.fetch(request)) ?? []).filter { !isShared($0) }
        guard candidates.count > 1 else { return 0 }
        func content(_ list: ShoppingList) -> Int { (list.items?.count ?? 0) + (list.stats?.count ?? 0) }
        let ordered = candidates.sorted {
            if content($0) != content($1) { return content($0) > content($1) }
            let (left, right) = ($0.createdAt ?? .distantFuture, $1.createdAt ?? .distantFuture)
            if left != right { return left < right }
            return ($0.uuid?.uuidString ?? "") < ($1.uuid?.uuidString ?? "")
        }
        let doomed = ordered.dropFirst().filter { content($0) == 0 }
        doomed.forEach(context.delete)
        context.saveIfNeeded()
        return doomed.count
    }

    // MARK: Artikel

    /// Macht aus eingetipptem oder gesprochenem Text einen Eintrag: Katalog-Artikel bei Treffer auf
    /// Name oder Alias, sonst Freitext mit der Kategorie, die diese Liste dafür gelernt hat.
    func entry(for text: String, in list: ShoppingList) -> Entry {
        let learned = learnedStats(in: list)
        if let item = catalog.match(text) {
            return Entry(key: item.id, name: item.name, catalogID: item.id,
                         categoryID: learned[item.id]?.categoryID ?? item.category)
        }
        let key = Catalog.freeTextKey(text)
        if let known = learned[key] {
            return Entry(key: key, name: known.name, catalogID: nil, categoryID: known.categoryID, icon: known.icon)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.prefix(1).uppercased() + trimmed.dropFirst()
        return Entry(key: key, name: name, catalogID: nil, categoryID: Catalog.fallbackCategoryID)
    }

    /// Setzt den Eintrag auf die Liste. Steht er schon offen darauf, erhöht sich nur die Anzahl.
    /// Als „hinzugefügt" (für die Häufigkeit) zählt nur ein neuer oder wieder geöffneter Artikel.
    /// Ohne `learns` merkt sich die Liste nichts: Angebote sollen keine Vorschläge werden.
    @discardableResult
    func add(_ entry: Entry, to list: ShoppingList, quantity: Int = 1, learns: Bool = true) -> ListItem {
        let item: ListItem
        if let existing = self.item(for: entry.key, in: list) {
            item = existing
            if existing.isDone {
                existing.isDone = false
                existing.doneAt = nil
                existing.quantity = Int32(clamped(quantity))
                existing.note = ""
                existing.addedAt = now()
                if learns { bump(entry, in: list) }
            } else {
                existing.quantity = Int32(clamped(Int(existing.quantity) + quantity))
            }
        } else {
            item = ListItem(context: context)
            context.place(item, nextTo: list)
            item.uuid = UUID()
            item.key = entry.key
            item.name = entry.name
            item.catalogID = entry.catalogID
            item.categoryID = entry.categoryID
            item.customIcon = entry.icon
            item.quantity = Int32(clamped(quantity))
            item.addedAt = now()
            item.list = list
            if learns { bump(entry, in: list) }
        }
        context.saveIfNeeded()
        return item
    }

    /// Das Minus im Hinzufügen-Raster: eins weniger; beim letzten verschwindet der Artikel,
    /// und das Hinzufügen zählt nicht mehr für die Häufigkeit. `entirely` nimmt ihn unabhängig von
    /// der Anzahl ganz herunter (Tipp auf eine Kachel, die schon auf der Liste steht).
    func takeBack(_ entry: Entry, from list: ShoppingList, entirely: Bool = false) {
        guard let item = item(for: entry.key, in: list), !item.isDone else { return }
        if item.quantity > 1, !entirely {
            item.quantity -= 1
        } else {
            context.delete(item)
            unbump(key: entry.key, in: list)
        }
        context.saveIfNeeded()
    }

    /// Abhaken und zurück. Der Artikel bleibt auf der Liste, bis aufgeräumt wird.
    func toggleDone(_ item: ListItem) {
        item.isDone.toggle()
        item.doneAt = item.isDone ? now() : nil
        context.saveIfNeeded()
    }

    func delete(_ item: ListItem) {
        context.delete(item)
        context.saveIfNeeded()
    }

    /// Verschiebt den Artikel auf eine andere Liste, mit Anzahl, Notiz, Bild und Haken. Steht er dort
    /// schon, wird er eins damit: offen zählt die Anzahl dazu, sonst gilt der verschobene. Gelernt wird, als
    /// wäre er gleich dort hinzugefügt worden; was die alte Liste nicht gelernt hat (Angebote), lernt auch
    /// die neue nicht.
    ///
    /// Es entsteht ein neuer Artikel: eigene und geteilte Listen liegen in verschiedenen Stores, und die
    /// Verknüpfung mit Home Assistant gehört zur alten Liste.
    @discardableResult
    func move(_ item: ListItem, to target: ShoppingList) -> ListItem? {
        // Gibt es das Ziel nicht mehr, bleibt der Artikel, wo er ist: auf einer gelöschten Liste wäre er verloren.
        guard let source = item.list, let target = list(withID: target.uuid), source != target else { return nil }
        let learned = stats(for: item.key, in: target).first
        let entry = Entry(key: item.key, name: item.name, catalogID: item.catalogID,
                          categoryID: learned?.categoryID ?? item.categoryID, icon: item.customIcon)
        let existing = self.item(for: item.key, in: target)
        let moved: ListItem
        if let existing, !existing.isDone {
            // Ein abgehakter Artikel ist schon gekauft und ändert am offenen nichts.
            if !item.isDone { existing.quantity = Int32(clamped(Int(existing.quantity) + Int(item.quantity))) }
            if existing.note.isEmpty { existing.note = item.note }
            if existing.customIcon == nil { existing.customIcon = item.customIcon }
            moved = existing
        } else {
            if let existing {
                moved = existing
            } else {
                moved = ListItem(context: context)
                context.place(moved, nextTo: target)
                moved.uuid = UUID()
                moved.key = entry.key
                moved.catalogID = entry.catalogID
                moved.list = target
            }
            moved.name = entry.name
            moved.categoryID = entry.categoryID
            moved.customIcon = entry.icon
            moved.quantity = item.quantity
            moved.note = item.note
            moved.isDone = item.isDone
            moved.doneAt = item.doneAt
            moved.addedAt = now()
            if !stats(for: item.key, in: source).isEmpty { bump(entry, in: target) }
        }
        unbump(key: item.key, in: source)
        context.delete(item)
        context.saveIfNeeded()
        return moved
    }

    /// Entfernt alle abgehakten Artikel. Liefert, wie viele es waren.
    @discardableResult
    func tidyUp(_ list: ShoppingList) -> Int {
        let done = (list.items ?? []).filter(\.isDone)
        done.forEach(context.delete)
        context.saveIfNeeded()
        return done.count
    }

    /// Änderungen aus dem Edit-Sheet. Ein neuer Name kann den Artikel zu einem anderen machen
    /// (anderer Katalog-Artikel oder Freitext); die gewählte Kategorie merkt sich die Liste.
    func update(_ item: ListItem, name: String, quantity: Int, note: String, categoryID: String) {
        guard let list = item.list else { return }
        var categoryID = categoryID
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != item.name {
            let oldKey = item.key
            let match = catalog.match(trimmed)
            let newKey = match?.id ?? Catalog.freeTextKey(trimmed)
            if newKey != oldKey {
                if categoryID == item.categoryID {
                    // Kategorie im Sheet nicht angefasst: sie folgt dem neuen Artikel („Mlich" → „Milch").
                    categoryID = entry(for: trimmed, in: list).categoryID
                }
                if let other = self.item(for: newKey, in: list), other != item {
                    // Den Artikel gibt es schon auf der Liste: der bearbeitete ersetzt ihn.
                    context.delete(other)
                }
                unbump(key: oldKey, in: list)
                item.key = newKey
                item.catalogID = match?.id
                // Ein Katalog-Artikel hat sein eigenes Bild; ein umbenannter Freitext-Artikel behält seins.
                if match != nil { item.customIcon = nil }
                bump(Entry(key: newKey, name: trimmed, catalogID: match?.id, categoryID: categoryID), in: list)
            }
            item.name = trimmed
        }
        item.quantity = Int32(clamped(quantity))
        item.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        item.categoryID = categoryID
        for stat in stats(for: item.key, in: list) {
            stat.categoryID = categoryID
            if stat.catalogID == nil {
                stat.name = item.name
                stat.customIcon = item.customIcon
            }
        }
        context.saveIfNeeded()
    }

    /// Gibt einem Freitext-Artikel ein eigenes Bild; `nil` bringt die Buchstaben-Kachel zurück.
    /// Die Liste merkt es sich wie die Kategorie. Katalog-Artikel behalten ihr Icon.
    func setIcon(_ icon: CustomIcon?, for item: ListItem) {
        guard let list = item.list else { return }
        let icon = item.catalogID == nil ? icon : nil
        item.customIcon = icon
        for stat in stats(for: item.key, in: list) where stat.catalogID == nil {
            stat.customIcon = icon
        }
        context.saveIfNeeded()
    }

    // MARK: Home Assistant

    /// Verbindet die Liste mit einer To-do-Liste in Home Assistant (`nil` trennt). Was bisher
    /// verknüpft war, wird vergessen: beim ersten Abgleich finden beide Seiten neu zusammen.
    func connect(_ list: ShoppingList, toHomeAssistantList entityID: String?) {
        guard list.haEntityID != entityID else { return }
        list.haEntityID = entityID
        list.haKnownUIDs = nil
        for item in list.items ?? [] {
            item.haUID = nil
            item.haSynced = nil
        }
        context.saveIfNeeded()
    }

    /// Führt Artikel zusammen, die es auf einer Liste doppelt gibt. Das passiert, wenn zwei Geräte
    /// denselben Artikel anlegen, bevor sie voneinander wissen (offline oder beim Import aus Home
    /// Assistant). Alle Geräte entscheiden gleich: der älteste bleibt, mit der größten Anzahl.
    @discardableResult
    func mergeDuplicateItems() -> Int {
        var merged = 0
        for list in lists() {
            let groups = Dictionary(grouping: (list.items ?? []).filter { !$0.isDeleted }, by: \.key)
            for items in groups.values where items.count > 1 {
                let ordered = items.sorted {
                    let (left, right) = ($0.addedAt ?? .distantFuture, $1.addedAt ?? .distantFuture)
                    if left != right { return left < right }
                    return ($0.uuid?.uuidString ?? "") < ($1.uuid?.uuidString ?? "")
                }
                let keeper = ordered[0]
                for other in ordered.dropFirst() {
                    keeper.quantity = max(keeper.quantity, other.quantity)
                    if keeper.note.isEmpty { keeper.note = other.note }
                    if keeper.customIcon == nil { keeper.customIcon = other.customIcon }
                    if !other.isDone, keeper.isDone {
                        keeper.isDone = false
                        keeper.doneAt = nil
                    }
                    if keeper.haUID == nil {
                        keeper.haUID = other.haUID
                        keeper.haSynced = other.haSynced
                    }
                    context.delete(other)
                    merged += 1
                }
            }
        }
        context.saveIfNeeded()
        return merged
    }

    // MARK: Vorschläge

    /// Alles, was sich hinzufügen lässt, nach Häufigkeit dieser Liste; bei Gleichstand in Katalog-Reihenfolge.
    func suggestions(for list: ShoppingList) -> [Entry] {
        let learned = learnedStats(in: list)
        var ranked: [(entry: Entry, score: Double, rank: Int)] = catalog.items.map { item in
            let known = learned[item.id]
            let entry = Entry(key: item.id, name: item.name, catalogID: item.id,
                              categoryID: known?.categoryID ?? item.category)
            return (entry, known?.score ?? 0, catalog.rank(of: item.id))
        }
        for (key, known) in learned where catalog.item(id: key) == nil {
            let entry = Entry(key: key, name: known.name, catalogID: nil, categoryID: known.categoryID, icon: known.icon)
            ranked.append((entry, known.score, Int.max))
        }
        return ranked.sorted {
            // Auf zwei Stellen gerundet: was am selben Tag dazukam, gilt als gleich häufig.
            let (left, right) = (($0.score * 100).rounded(), ($1.score * 100).rounded())
            if left != right { return left > right }
            if $0.rank != $1.rank { return $0.rank < $1.rank }
            return $0.entry.name.localizedStandardCompare($1.entry.name) == .orderedAscending
        }.map(\.entry)
    }

    /// Die zuletzt hinzugefügten Artikel dieser Liste, neueste zuerst.
    func recent(for list: ShoppingList, limit: Int = ShoppingActions.recentLimit) -> [Entry] {
        learnedStats(in: list)
            .compactMap { key, known -> (Entry, Date)? in
                guard let date = known.lastAddedAt else { return nil }
                let name = known.catalogID.flatMap { catalog.item(id: $0)?.name } ?? known.name
                let icon = known.catalogID == nil ? known.icon : nil
                return (Entry(key: key, name: name, catalogID: known.catalogID, categoryID: known.categoryID, icon: icon), date)
            }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    /// Treffer für das Suchfeld: zuerst, was mit der Eingabe beginnt, dann nach der Reihenfolge von `entries`.
    func search(_ query: String, in entries: [Entry]) -> [Entry] {
        let normalized = Catalog.normalize(query)
        guard !normalized.isEmpty else { return [] }
        return entries.enumerated()
            .compactMap { index, entry -> (quality: Int, index: Int, entry: Entry)? in
                let quality = if let id = entry.catalogID {
                    catalog.matchQuality(of: id, normalizedQuery: normalized)
                } else {
                    Catalog.matchQuality(term: Catalog.normalize(entry.name), query: normalized)
                }
                return quality.map { ($0, index, entry) }
            }
            .sorted { ($0.quality, $0.index) < ($1.quality, $1.index) }
            .map(\.entry)
    }

    /// Freitext-Artikel, die über alle Listen mindestens `minimum`-mal hinzugefügt wurden, häufigste
    /// zuerst: die Kandidaten für den nächsten Icon-Bogen. Name und Kategorie stammen vom jüngsten Kauf.
    func iconCandidates(minimum: Int = ShoppingActions.iconCandidateMinimum) -> [IconCandidate] {
        var found: [String: IconCandidate] = [:]
        var newest: [String: Date] = [:]
        for list in lists() {
            for stat in list.stats ?? [] where !stat.isDeleted && stat.catalogID == nil {
                var candidate = found[stat.key] ?? IconCandidate(
                    key: stat.key, name: stat.name, categoryID: stat.categoryID, count: 0, lists: [])
                candidate.count += Int(stat.addCount)
                if !candidate.lists.contains(list.name) { candidate.lists.append(list.name) }
                if candidate.icon == nil { candidate.icon = stat.customIcon }
                let date = stat.lastAddedAt ?? .distantPast
                if date >= newest[stat.key] ?? .distantPast {
                    newest[stat.key] = date
                    candidate.name = stat.name
                    candidate.categoryID = stat.categoryID
                }
                found[stat.key] = candidate
            }
        }
        return found.values.filter { $0.count >= minimum }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Nimmt einen gelernten Freitext-Artikel aus den Vorschlägen (z. B. einen Tippfehler).
    func forget(_ entry: Entry, in list: ShoppingList) {
        stats(for: entry.key, in: list).forEach(context.delete)
        context.saveIfNeeded()
    }

    // MARK: Intern

    private func clamped(_ quantity: Int) -> Int {
        min(max(quantity, 1), QuantityParser.maximum)
    }

    func item(for key: String, in list: ShoppingList) -> ListItem? {
        list.items?.first { $0.key == key && !$0.isDeleted }
    }

    private func stats(for key: String, in list: ShoppingList) -> [ItemStat] {
        (list.stats ?? []).filter { $0.key == key && !$0.isDeleted }
    }

    private func bump(_ entry: Entry, in list: ShoppingList) {
        let date = now()
        let stat: ItemStat
        if let existing = stats(for: entry.key, in: list).max(by: { $0.addCount < $1.addCount }) {
            stat = existing
        } else {
            stat = ItemStat(context: context)
            context.place(stat, nextTo: list)
            stat.key = entry.key
            stat.catalogID = entry.catalogID
            stat.categoryID = entry.categoryID
            stat.customIcon = entry.icon
            stat.list = list
        }
        stat.name = entry.name
        stat.score = Frequency.bumped(stat.score, since: stat.lastAddedAt, now: date)
        stat.addCount += 1
        stat.lastAddedAt = date
    }

    private func unbump(key: String, in list: ShoppingList) {
        guard let stat = stats(for: key, in: list).max(by: { $0.addCount < $1.addCount }) else { return }
        stat.addCount -= 1
        stat.score = max(stat.score - 1, 0)
        // Ein Freitext-Artikel, der nie wirklich auf der Liste blieb, soll kein Vorschlag werden.
        if stat.addCount <= 0, stat.catalogID == nil { context.delete(stat) }
    }

    /// Gelerntes je Schlüssel. Nach einem CloudKit-Abgleich kann es zu einem Schlüssel mehrere
    /// `ItemStat` geben (zwei Geräte haben offline denselben Artikel hinzugefügt); sie zählen zusammen.
    private func learnedStats(in list: ShoppingList) -> [String: Learned] {
        let date = now()
        var result: [String: Learned] = [:]
        for stat in list.stats ?? [] where !stat.isDeleted {
            let score = Frequency.decayed(stat.score, since: stat.lastAddedAt, now: date)
            guard var known = result[stat.key] else {
                result[stat.key] = Learned(name: stat.name, catalogID: stat.catalogID, categoryID: stat.categoryID,
                                           icon: stat.customIcon, score: score, lastAddedAt: stat.lastAddedAt)
                continue
            }
            known.score += score
            if known.icon == nil { known.icon = stat.customIcon }
            if let other = stat.lastAddedAt, other > (known.lastAddedAt ?? .distantPast) {
                known.lastAddedAt = other
                known.name = stat.name
                known.categoryID = stat.categoryID
                if let icon = stat.customIcon { known.icon = icon }
            }
            result[stat.key] = known
        }
        return result
    }

    private struct Learned {
        var name: String
        var catalogID: String?
        var categoryID: String
        var icon: CustomIcon?
        /// Bereits auf den heutigen Stand heruntergerechnet.
        var score: Double
        var lastAddedAt: Date?
    }
}
