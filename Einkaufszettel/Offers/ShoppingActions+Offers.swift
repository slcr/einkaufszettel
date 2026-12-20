import CoreData

// Liegt bei den Angeboten, nicht in `ShoppingActions.swift`: das Widget übersetzt das Modell mit,
// kennt aber keine Angebote.
extension ShoppingActions {
    /// Der Artikel, den ein Angebot auf die Liste setzt: genau dieses Produkt mit Marke und Name
    /// („St. Albray Weichkäse"), in der Rubrik „Angebote". Bewusst ohne Katalog: kein Abgleich mit
    /// „Käse" & Co., kein Zusammenlegen mit Artikeln des Zettels.
    func entry(for offer: Offer) -> Entry {
        Entry(key: offer.market.itemKey(for: offer.itemName), name: offer.itemName, catalogID: nil,
              categoryID: Catalog.offersCategory.id)
    }

    /// Setzt das Angebot auf die Liste, ohne es als Vorschlag zu lernen.
    @discardableResult
    func add(_ offer: Offer, to list: ShoppingList) -> ListItem {
        add(entry(for: offer), to: list, learns: false)
    }
}
