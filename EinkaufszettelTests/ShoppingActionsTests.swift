import CoreData
import Foundation
import Testing
@testable import Einkaufszettel

struct ShoppingActionsTests {
    let persistence = Persistence(.inMemory)
    let clock = Clock()
    let actions: ShoppingActions
    let list: ShoppingList

    /// Stellbare Uhr, damit Häufigkeit und „Zuletzt" ohne Warten prüfbar sind.
    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        func advance(days: Double) { now.addTimeInterval(days * 86_400) }
    }

    init() {
        let clock = clock
        actions = ShoppingActions(context: persistence.viewContext, now: { clock.now })
        list = actions.createList(named: "Einkauf")
    }

    private func add(_ text: String, quantity: Int = 1) -> ListItem {
        actions.add(actions.entry(for: text, in: list), to: list, quantity: quantity)
    }

    private func stat(_ key: String) -> ItemStat? {
        list.stats?.first { $0.key == key }
    }

    // MARK: Verschieben

    @Test func `moving takes everything along and the new list learns the item`() throws {
        let drugstore = actions.createList(named: "Drogerie")
        let item = add("Zahnseide", quantity: 2)
        actions.update(item, name: item.name, quantity: 2, note: "gewachst", categoryID: "drogerie")
        actions.setIcon(.catalog("zahnpasta"), for: item)
        item.haUID = "abc"

        let moved = try #require(actions.move(item, to: drugstore))
        #expect(list.items?.isEmpty == true)
        #expect(drugstore.items == [moved])
        #expect(moved.name == "Zahnseide")
        #expect(moved.quantity == 2)
        #expect(moved.note == "gewachst")
        #expect(moved.categoryID == "drogerie")
        #expect(moved.customIcon == .catalog("zahnpasta"))
        // Die Verknüpfung mit Home Assistant gehört zur alten Liste.
        #expect(moved.haUID == nil)
        #expect(stat("frei:zahnseide") == nil)
        #expect(drugstore.stats?.first { $0.key == "frei:zahnseide" }?.addCount == 1)

        // Und wieder zurück.
        let back = try #require(actions.move(moved, to: list))
        #expect(drugstore.items?.isEmpty == true)
        #expect(back.quantity == 2)
        #expect(back.note == "gewachst")
        #expect(stat("frei:zahnseide")?.addCount == 1)
    }

    /// Teilt ein anderes Gerät eine Liste, zieht sie in iCloud um: der Import löscht sie und legt sie mit
    /// derselben UUID neu an. Ein offenes Menü kennt dann nur noch die alte.
    private func recreateLikeCloudKit(_ uuid: UUID) async throws {
        let background = persistence.container.newBackgroundContext()
        try await background.perform {
            let request = NSFetchRequest<ShoppingList>(entityName: "ShoppingList")
            request.predicate = NSPredicate(format: "uuid == %@", uuid as CVarArg)
            for old in try background.fetch(request) { background.delete(old) }
            let new = ShoppingList(context: background)
            new.uuid = uuid
            new.name = "Drogerie"
            new.createdAt = Date()
            try background.save()
        }
    }

    @Test(arguments: [true, false])
    func `moving to a list that iCloud just recreated never loses the item`(merged: Bool) async throws {
        let drugstore = actions.createList(named: "Drogerie")
        let uuid = try #require(drugstore.uuid)
        let item = add("Zahnseide")
        persistence.viewContext.automaticallyMergesChangesFromParent = merged
        try await recreateLikeCloudKit(uuid)
        if merged {
            for _ in 0..<100 where drugstore.managedObjectContext != nil && !drugstore.isDeleted {
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        actions.move(item, to: drugstore)

        let check = persistence.container.newBackgroundContext()
        let names = try await check.perform {
            try check.fetch(NSFetchRequest<ListItem>(entityName: "ListItem")).map { "\($0.list?.name ?? "-"): \($0.name)" }
        }
        #expect(names == ["Drogerie: Zahnseide"])
    }

    @Test func `moving to a deleted list leaves the item where it was`() {
        let drugstore = actions.createList(named: "Drogerie")
        let item = add("Zahnseide")
        actions.delete(drugstore)
        #expect(actions.move(item, to: drugstore) == nil)
        #expect(list.items == [item])
        #expect(stat("frei:zahnseide")?.addCount == 1)
    }

    @Test func `moving onto an open item adds up, onto a done one reopens it`() throws {
        let drugstore = actions.createList(named: "Drogerie")
        let entry = actions.entry(for: "Zahnpasta", in: drugstore)
        let there = actions.add(entry, to: drugstore, quantity: 2)
        #expect(actions.move(add("Zahnpasta", quantity: 3), to: drugstore) == there)
        #expect(there.quantity == 5)

        actions.toggleDone(there)
        #expect(actions.move(add("Zahnpasta"), to: drugstore) == there)
        #expect(there.quantity == 1)
        #expect(!there.isDone)
        #expect(there.doneAt == nil)
        #expect(drugstore.items?.count == 1)

        // Ein abgehakter Artikel zählt beim offenen nicht dazu.
        let done = add("Zahnpasta", quantity: 4)
        actions.toggleDone(done)
        actions.move(done, to: drugstore)
        #expect(there.quantity == 1)
        #expect(!there.isDone)
    }

    @Test func `moving an unlearned item does not teach the new list, same list is a no-op`() throws {
        let drugstore = actions.createList(named: "Drogerie")
        let entry = Entry(key: "angebot:lidl:1", name: "Duschgel", catalogID: nil, categoryID: "drogerie")
        let item = actions.add(entry, to: list, learns: false)
        #expect(actions.move(item, to: list) == nil)
        #expect(list.items == [item])
        let moved = try #require(actions.move(item, to: drugstore))
        #expect(moved.key == "angebot:lidl:1")
        #expect(drugstore.stats?.isEmpty != false)
    }

    @Test func `adding a catalog item creates one open item and counts once`() throws {
        let item = add("Klopapier")
        #expect(item.key == "toilettenpapier")
        #expect(item.name == "Toilettenpapier")
        #expect(item.categoryID == "haushalt")
        #expect(item.quantity == 1)
        #expect(!item.isDone)
        #expect(try #require(stat("toilettenpapier")).addCount == 1)
    }

    @Test func `adding again raises the quantity but not the frequency`() throws {
        _ = add("Milch")
        let item = add("Milch", quantity: 2)
        #expect(list.items?.count == 1)
        #expect(item.quantity == 3)
        #expect(try #require(stat("milch")).addCount == 1)
    }

    @Test func `free text becomes its own item in Sonstiges`() {
        let item = add("hefeflocken")
        #expect(item.catalogID == nil)
        #expect(item.name == "Hefeflocken")
        #expect(item.key == "frei:hefeflocken")
        #expect(item.categoryID == Catalog.fallbackCategoryID)
        #expect(add("HEFEFLOCKEN") == item)
    }

    @Test func `take back lowers the quantity and finally removes item and count`() {
        _ = add("Milch", quantity: 2)
        let entry = actions.entry(for: "Milch", in: list)
        actions.takeBack(entry, from: list)
        #expect(list.items?.first?.quantity == 1)
        actions.takeBack(entry, from: list)
        #expect(list.items?.isEmpty == true)
        #expect(stat("milch")?.addCount == 0)
    }

    @Test func `taking back entirely removes the item whatever its quantity`() {
        _ = add("Milch", quantity: 3)
        actions.takeBack(actions.entry(for: "Milch", in: list), from: list, entirely: true)
        #expect(list.items?.isEmpty == true)
        #expect(stat("milch")?.addCount == 0)
    }

    @Test func `taking back a mistyped free text forgets it`() {
        _ = add("Mlich")
        actions.takeBack(actions.entry(for: "Mlich", in: list), from: list)
        #expect(list.stats?.isEmpty == true)
        #expect(!actions.suggestions(for: list).contains { $0.name == "Mlich" })
    }

    @Test func `checked items stay until tidy up`() {
        let milk = add("Milch")
        _ = add("Brot")
        actions.toggleDone(milk)
        #expect(milk.isDone)
        #expect(milk.doneAt != nil)
        #expect(list.items?.count == 2)

        actions.toggleDone(milk)
        #expect(!milk.isDone)
        #expect(milk.doneAt == nil)

        actions.toggleDone(milk)
        #expect(actions.tidyUp(list) == 1)
        #expect(list.items?.map(\.key) == ["brot"])
        #expect(actions.tidyUp(list) == 0)
    }

    @Test func `adding a checked item reopens it as a new purchase`() throws {
        let milk = add("Milch", quantity: 3)
        actions.toggleDone(milk)
        let again = add("Milch")
        #expect(again == milk)
        #expect(!again.isDone)
        #expect(again.quantity == 1)
        #expect(try #require(stat("milch")).addCount == 2)
    }

    @Test func `suggestions start in catalog order and follow frequency`() {
        #expect(actions.suggestions(for: list).prefix(3).map(\.key) == ["milch", "eier", "bananen"])

        _ = add("Zahnpasta")
        _ = add("Hefeflocken")
        let keys = actions.suggestions(for: list).map(\.key)
        // Beide einmal hinzugefügt: der Katalog-Artikel steht vor dem Freitext, beide vor dem Rest.
        #expect(Array(keys.prefix(3)) == ["zahnpasta", "frei:hefeflocken", "milch"])
        #expect(keys.count == 158)
    }

    @Test func `recent purchases outrank old ones`() {
        let pasta = add("Nudeln")
        actions.toggleDone(pasta)
        actions.tidyUp(list)
        clock.advance(days: 30)
        actions.toggleDone(add("Nudeln"))
        actions.tidyUp(list)
        clock.advance(days: 360)
        _ = add("Reis")
        // Zwei alte Käufe (zusammen unter 0,2) wiegen weniger als ein frischer.
        #expect(actions.suggestions(for: list).prefix(2).map(\.key) == ["reis", "nudeln"])
        #expect(actions.recent(for: list).map(\.key) == ["reis", "nudeln"])
    }

    @Test func `editing remembers the category of free text`() {
        let item = add("Hefeflocken")
        actions.update(item, name: "Hefeflocken", quantity: 2, note: " Barista ", categoryID: "kuehlregal")
        #expect(item.quantity == 2)
        #expect(item.note == "Barista")
        #expect(item.categoryID == "kuehlregal")

        actions.toggleDone(item)
        actions.tidyUp(list)
        #expect(add("hefeflocken").categoryID == "kuehlregal")
    }

    @Test func `renaming a typo to a catalog item adopts icon and category`() throws {
        let item = add("Mlich")
        actions.update(item, name: "Milch", quantity: 1, note: "", categoryID: item.categoryID)
        #expect(item.key == "milch")
        #expect(item.catalogID == "milch")
        #expect(item.categoryID == "kuehlregal")
        #expect(stat("frei:mlich") == nil)
        #expect(try #require(stat("milch")).addCount == 1)
    }

    @Test func `renaming onto an existing item keeps a single item`() {
        _ = add("Milch")
        let typo = add("Mlich")
        actions.update(typo, name: "Milch", quantity: 4, note: "", categoryID: typo.categoryID)
        #expect(list.items?.count == 1)
        #expect(list.items?.first?.quantity == 4)
    }

    @Test func `a chosen picture is remembered and comes back with the article`() throws {
        let item = add("Hefeflocken")
        actions.setIcon(.catalog("mehl"), for: item)
        #expect(item.customIcon == .catalog("mehl"))
        #expect(try #require(stat("frei:hefeflocken")).customIcon == .catalog("mehl"))

        actions.toggleDone(item)
        actions.tidyUp(list)
        #expect(actions.suggestions(for: list).first { $0.key == "frei:hefeflocken" }?.icon == .catalog("mehl"))
        #expect(actions.recent(for: list).first?.icon == .catalog("mehl"))
        #expect(add("hefeflocken").customIcon == .catalog("mehl"))
    }

    @Test func `a photo replaces the catalog picture and removing brings the letter back`() throws {
        let item = add("Zahnseide")
        let photo = Data([1, 2, 3])
        actions.setIcon(.catalog("zahnpasta"), for: item)
        actions.setIcon(.photo(photo), for: item)
        #expect(item.iconID == nil)
        #expect(item.photo == photo)
        #expect(try #require(stat("frei:zahnseide")).customIcon == .photo(photo))

        actions.setIcon(nil, for: item)
        #expect(item.customIcon == nil)
        #expect(try #require(stat("frei:zahnseide")).customIcon == nil)
    }

    @Test func `catalog articles keep their own icon`() throws {
        let milk = add("Milch")
        actions.setIcon(.catalog("brot"), for: milk)
        #expect(milk.customIcon == nil)
        #expect(try #require(stat("milch")).customIcon == nil)
    }

    @Test func `renaming keeps the picture unless the article becomes a catalog one`() throws {
        let item = add("Hefeflocken")
        actions.setIcon(.catalog("mehl"), for: item)
        actions.update(item, name: "Hefeflocken fein", quantity: 1, note: "", categoryID: item.categoryID)
        #expect(item.customIcon == .catalog("mehl"))
        #expect(try #require(stat("frei:hefeflocken fein")).customIcon == .catalog("mehl"))

        actions.update(item, name: "Milch", quantity: 1, note: "", categoryID: item.categoryID)
        #expect(item.catalogID == "milch")
        #expect(item.customIcon == nil)
    }

    @Test func `free text bought three times across lists becomes an icon candidate`() throws {
        let drugstore = actions.createList(named: "Drogerie")
        func buy(_ text: String, on list: ShoppingList) {
            let item = actions.add(actions.entry(for: text, in: list), to: list)
            actions.toggleDone(item)
            actions.tidyUp(list)
        }
        buy("Zahnseide", on: list)
        buy("Zahnseide", on: drugstore)
        buy("Zahnseide", on: drugstore)
        buy("Hefeflocken", on: list)
        buy("Hefeflocken", on: list)
        for _ in 0..<4 { buy("Milch", on: list) }

        let candidates = actions.iconCandidates()
        #expect(candidates.map(\.name) == ["Zahnseide"])
        let floss = try #require(candidates.first)
        #expect(floss.count == 3)
        #expect(floss.lists == ["Einkauf", "Drogerie"])
    }

    @Test func `search ranks prefix matches first and finds aliases`() {
        let suggestions = actions.suggestions(for: list)
        #expect(actions.search("mil", in: suggestions).first?.key == "milch")
        #expect(actions.search("klopap", in: suggestions).map(\.key) == ["toilettenpapier"])
        #expect(actions.search("milch", in: suggestions).map(\.key).contains("buttermilch"))
        #expect(actions.search("  ", in: suggestions).isEmpty)
    }

    @Test func `forgetting removes a learned free text`() {
        let item = add("Hefeflocken")
        actions.delete(item)
        let entry = actions.entry(for: "Hefeflocken", in: list)
        #expect(actions.suggestions(for: list).contains(entry))
        actions.forget(entry, in: list)
        #expect(!actions.suggestions(for: list).contains { $0.key == entry.key })
    }

    @Test func `lists are created in order and a default exists`() {
        let second = actions.createList(named: " Drogerie ")
        #expect(second.name == "Drogerie")
        #expect(second.sortIndex > list.sortIndex)
        #expect(actions.ensureDefaultList() == list)
        actions.rename(second, to: "  ")
        #expect(second.name == "Drogerie")
    }

    @Test func `quantities stay within bounds`() {
        #expect(add("Milch", quantity: 500).quantity == 99)
        #expect(add("Brot", quantity: 0).quantity == 1)
    }

    // MARK: Doppelte Standardliste nach dem ersten Abgleich

    private func listNames() -> [String] {
        ((try? persistence.viewContext.fetch(NSFetchRequest<ShoppingList>(entityName: "ShoppingList"))) ?? [])
            .map(\.name).sorted()
    }

    @Test func `an empty duplicate of the default list is removed`() {
        _ = add("Milch")
        actions.createList(named: "Einkauf")
        actions.createList(named: "Drogerie")
        #expect(actions.removeEmptyDuplicateDefaultLists() == 1)
        #expect(listNames() == ["Drogerie", "Einkauf"])
        #expect(list.items?.count == 1)
    }

    @Test func `of two empty default lists the older one stays`() throws {
        clock.advance(days: 1)
        let younger = actions.createList(named: "Einkauf")
        #expect(actions.removeEmptyDuplicateDefaultLists() == 1)
        #expect(younger.isDeleted || younger.managedObjectContext == nil)
        #expect(listNames() == ["Einkauf"])
    }

    @Test func `duplicates with content and shared lists are kept`() {
        _ = add("Milch")
        let second = actions.createList(named: "Einkauf")
        actions.add(actions.entry(for: "Brot", in: second), to: second)
        let shared = actions.createList(named: "Einkauf")
        #expect(actions.removeEmptyDuplicateDefaultLists(isShared: { $0 == shared }) == 0)
        #expect(listNames() == ["Einkauf", "Einkauf", "Einkauf"])
    }

    // MARK: Sprache (Siri)

    @Test func `a spoken item goes to the list where it is bought most often`() {
        let drugstore = actions.createList(named: "Drogerie")
        for _ in 0..<2 {
            let item = actions.add(actions.entry(for: "Zahnpasta", in: drugstore), to: drugstore)
            actions.delete(item)
        }
        _ = add("Zahnpasta")
        #expect(actions.listForVoice("Zahncreme") == drugstore)
        #expect(VoiceAdd.add("Zahncreme", using: actions) == "Zahnpasta steht auf der Liste Drogerie.")
        #expect(drugstore.items?.map(\.key) == ["zahnpasta"])
    }

    @Test func `an unknown spoken item goes to Einkauf and counts up`() {
        actions.createList(named: "Drogerie")
        #expect(VoiceAdd.add("drachenfrucht", using: actions) == "Drachenfrucht steht auf dem Einkaufszettel.")
        #expect(VoiceAdd.add("Drachenfrucht", using: actions) == "Drachenfrucht steht jetzt 2-mal auf dem Einkaufszettel.")
        #expect(list.items?.count == 1)
    }

    @Test func `the widget shows open items in walking order and checked ones last`() {
        let (milk, bread, bananas, eggs) = (add("Milch"), add("Brot"), add("Bananen"), add("Eier"))
        actions.toggleDone(bananas)
        #expect(actions.widgetOrder(of: list) == [bread, eggs, milk, bananas])
    }

    @Test func `the widget falls back to Einkauf when its list is gone`() throws {
        let hardware = actions.createList(named: "Baumarkt")
        let id = try #require(hardware.uuid?.uuidString)
        #expect(actions.list(forWidget: id) == hardware)
        actions.delete(hardware)
        #expect(actions.list(forWidget: id) == list)
        #expect(actions.list(forWidget: nil) == list)
    }

    @Test func `the added articles are found by the names we use`() {
        #expect(actions.entry(for: "Teebeutel", in: list).key == "tee")
        #expect(actions.entry(for: "passierte Tomaten", in: list).key == "passierte-tomaten")
        #expect(actions.entry(for: "Erdbeeren", in: list).key == "erdbeeren")
        #expect(actions.entry(for: "Tiefkühl-Erdbeeren", in: list).key == "tk-erdbeeren")
        #expect(actions.entry(for: "Oatly", in: list).key == "oatly-barista")
        #expect(actions.entry(for: "Hafermilch", in: list).key == "hafermilch")
    }
}
