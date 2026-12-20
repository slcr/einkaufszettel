import CoreData

// Liegt bei den Angeboten, nicht in `ShoppingActions.swift`: das Widget übersetzt das Modell mit,
// kennt aber keine Angebote.
extension ShoppingActions {
    /// Der Artikel, den ein Angebot auf die Liste setzt. Jedes Angebot ist ein eigener Artikel mit
    /// seinem Namen samt Marke („St. Albray Weichkäse"), damit sich zwei Milch-Angebote einzeln wählen
    /// lassen. Kategorie und Icon kommen vom passenden Katalog-Artikel. Heißt das Angebot genau wie
    /// ein Katalog-Artikel („Avocado"), ist es dieser.
    func entry(for offer: Offer, catalogID: String?, in list: ShoppingList) -> Entry {
        if let item = catalog.match(offer.itemName) { return entry(for: item.name, in: list) }
        let entry = entry(for: offer.itemName, in: list)
        // Hat die Liste für den Namen schon Kategorie oder Bild gelernt, gilt das.
        guard entry.icon == nil, entry.categoryID == Catalog.fallbackCategoryID,
              let catalogID, let item = catalog.item(id: catalogID)
        else { return entry }
        return Entry(key: entry.key, name: entry.name, catalogID: nil, categoryID: item.category, icon: .catalog(item.id))
    }

    /// Setzt das Angebot auf die Liste, ohne es als Vorschlag zu lernen.
    @discardableResult
    func add(_ offer: Offer, catalogID: String?, to list: ShoppingList) -> ListItem {
        add(entry(for: offer, catalogID: catalogID, in: list), to: list, learns: false)
    }
}
