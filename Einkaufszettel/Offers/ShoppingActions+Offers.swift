import CoreData

// Liegt bei den Angeboten, nicht in `ShoppingActions.swift`: das Widget übersetzt das Modell mit,
// kennt aber keine Angebote.
extension ShoppingActions {
    /// Der Eintrag, den ein Angebot auf die Liste setzt: der passende Katalog-Artikel, sonst ein
    /// Freitext-Artikel mit dem Namen des Angebots.
    func entry(for offer: Offer, catalogID: String?, in list: ShoppingList) -> Entry {
        let name = catalogID.flatMap { catalog.item(id: $0)?.name } ?? offer.name
        return entry(for: name, in: list)
    }

    /// Setzt das Angebot auf die Liste. Heißt der Artikel anders als das Angebot, steht das Angebot
    /// in der Notiz („Kartoffeln" mit „Kleine Speisekartoffeln „Drillinge""), sofern die noch leer ist.
    /// Markt und Preis zeigt die Liste selbst, solange das Angebot gilt.
    @discardableResult
    func add(_ offer: Offer, catalogID: String?, to list: ShoppingList) -> ListItem {
        let entry = entry(for: offer, catalogID: catalogID, in: list)
        let item = add(entry, to: list)
        if item.note.isEmpty, Catalog.normalize(offer.name) != Catalog.normalize(item.name) {
            item.note = offer.name
            context.saveIfNeeded()
        }
        return item
    }
}
