import CoreData

// Die Klassen gehören zu `Einkaufszettel.xcdatamodeld`. Sie sind bewusst nicht an den Main Actor
// gebunden: ein Managed Object gehört zu seinem Kontext, nicht zu einem Actor.
// Alle Attribute sind optional oder haben einen Standardwert, weil CloudKit das verlangt.

/// Eine Einkaufsliste. Sie ist die Wurzel dessen, was per CloudKit geteilt wird:
/// Artikel und Gelerntes (`ItemStat`) hängen an ihr.
@objc(ShoppingList)
nonisolated final class ShoppingList: NSManagedObject, Identifiable {
    @NSManaged var uuid: UUID?
    @NSManaged var name: String
    @NSManaged var sortIndex: Int32
    @NSManaged var createdAt: Date?
    /// Die To-do-Liste in Home Assistant, mit der diese Liste abgeglichen wird (z. B. `todo.einkauf`).
    @NSManaged var haEntityID: String?
    /// UIDs der HA-Einträge, die beim letzten Abgleich zu einem Artikel gehörten (eine je Zeile).
    /// Fehlt zu einer davon der Artikel, wurde er in der App entfernt; eine unbekannte UID ist neu in HA.
    @NSManaged var haKnownUIDs: String?
    @NSManaged var items: Set<ListItem>?
    @NSManaged var stats: Set<ItemStat>?
}

/// Ein Artikel auf einer Liste. Pro Liste gibt es höchstens einen Artikel je `key`.
@objc(ListItem)
nonisolated final class ListItem: NSManagedObject, Identifiable {
    @NSManaged var uuid: UUID?
    /// Katalog-ID oder `frei:<normalisierter Name>`, siehe `Catalog.freeTextKey`.
    @NSManaged var key: String
    @NSManaged var name: String
    @NSManaged var catalogID: String?
    @NSManaged var categoryID: String
    @NSManaged var quantity: Int32
    @NSManaged var note: String
    /// Abgehakt. Der Artikel bleibt sichtbar, bis aufgeräumt wird.
    @NSManaged var isDone: Bool
    @NSManaged var doneAt: Date?
    @NSManaged var addedAt: Date?
    /// UID des zugehörigen Eintrags in Home Assistant.
    @NSManaged var haUID: String?
    /// Der Stand, der zuletzt mit Home Assistant übereinstimmte (`HAState.encoded`). Weicht der Artikel
    /// davon ab, hat die App geändert; weicht nur HA ab, hat HA geändert.
    @NSManaged var haSynced: String?
    /// Das selbst gewählte Bild eines Freitext-Artikels, siehe `CustomIcon`.
    @NSManaged var iconID: String?
    @NSManaged var photo: Data?
    @NSManaged var list: ShoppingList?
}

/// Was eine Liste über einen Artikel gelernt hat: wie oft und wann zuletzt er hinzugefügt wurde
/// und in welche Kategorie er gehört. Daraus entsteht die Reihenfolge beim Hinzufügen.
@objc(ItemStat)
nonisolated final class ItemStat: NSManagedObject, Identifiable {
    @NSManaged var key: String
    @NSManaged var name: String
    @NSManaged var catalogID: String?
    @NSManaged var categoryID: String
    /// Zerfallende Häufigkeit zum Zeitpunkt `lastAddedAt`, siehe `Frequency`.
    @NSManaged var score: Double
    @NSManaged var addCount: Int32
    @NSManaged var lastAddedAt: Date?
    /// Das selbst gewählte Bild eines Freitext-Artikels, siehe `CustomIcon`.
    @NSManaged var iconID: String?
    @NSManaged var photo: Data?
    @NSManaged var list: ShoppingList?
}

/// Das Bild, das ein Freitext-Artikel statt der Buchstaben-Kachel zeigt: eines der Katalog-Icons
/// oder ein eigenes Foto. Die Liste merkt es sich wie die Kategorie (`ItemStat`) und gibt es jedem
/// Artikel mit, der daraus entsteht (`ListItem`); so wird es mit der Liste geteilt.
nonisolated enum CustomIcon: Hashable, Sendable {
    /// Die Katalog-ID, deren Icon der Artikel zeigt.
    case catalog(String)
    /// Ein fertig zugeschnittenes Foto als PNG, siehe `PhotoIcon`.
    case photo(Data)
}

/// Was ein eigenes Bild speichern kann. Foto und Katalog-Bild schließen sich aus.
nonisolated protocol IconCarrying: AnyObject {
    var iconID: String? { get set }
    var photo: Data? { get set }
}

extension ListItem: IconCarrying {}
extension ItemStat: IconCarrying {}

nonisolated extension IconCarrying {
    var customIcon: CustomIcon? {
        get {
            if let photo { return .photo(photo) }
            return iconID.map(CustomIcon.catalog)
        }
        set {
            // Nur schreiben, was sich ändert: sonst lädt iCloud dasselbe Foto noch einmal hoch.
            guard newValue != customIcon else { return }
            switch newValue {
            case .catalog(let id): (iconID, photo) = (id, nil)
            case .photo(let data): (iconID, photo) = (nil, data)
            case nil: (iconID, photo) = (nil, nil)
            }
        }
    }
}
