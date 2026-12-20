import Foundation

nonisolated struct ItemCategory: Identifiable, Hashable, Decodable, Sendable {
    let id: String
    let name: String
    /// SF Symbol für Überschriften und Chips.
    let symbol: String
}

nonisolated struct CatalogItem: Identifiable, Hashable, Decodable, Sendable {
    /// Zugleich Name des Icons im Asset-Katalog (`Icons/<id>`).
    let id: String
    let name: String
    let category: String
    /// Andere Schreibweisen für Suche und Sprache, z. B. „Klopapier".
    let aliases: [String]
    /// Name für die schmale Kachel im Hinzufügen-Raster; „|" markiert eine Wortfuge, an der er
    /// umbrechen darf („Spül|maschinen|tabs"). Siehe `TileText`.
    let tileMarkup: String

    private enum CodingKeys: String, CodingKey { case id, name, category, aliases, tile }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        category = try values.decode(String.self, forKey: .category)
        aliases = try values.decodeIfPresent([String].self, forKey: .aliases) ?? []
        tileMarkup = try values.decodeIfPresent(String.self, forKey: .tile) ?? name
    }
}

/// Der mitgelieferte Katalog typischer Artikel (`Resources/Katalog.json`).
/// Die Reihenfolge der Artikel ist die Startsortierung, solange eine Liste keinen eigenen Verlauf hat.
nonisolated struct Catalog: Sendable {
    static let fallbackCategoryID = "sonstiges"
    /// Artikel aus der Angebotsliste: eigene Rubrik ganz oben, getrennt vom Katalog.
    static let offersCategory = ItemCategory(id: "angebote", name: "Angebote", symbol: "tag")

    let categories: [ItemCategory]
    let items: [CatalogItem]

    private let itemsByID: [String: CatalogItem]
    private let rankByID: [String: Int]
    private let categoriesByID: [String: ItemCategory]
    private let categoryOrder: [String: Int]
    /// Normalisierter Name oder Alias → Artikel-ID.
    private let idByTerm: [String: String]
    /// Normalisierte Suchbegriffe je Artikel, Name zuerst.
    private let termsByID: [String: [String]]

    static let bundled: Catalog = {
        guard let url = Bundle(for: ShoppingList.self).url(forResource: "Katalog", withExtension: "json") else {
            fatalError("Katalog.json fehlt im Bundle")
        }
        do {
            return try Catalog(data: Data(contentsOf: url))
        } catch {
            fatalError("Katalog.json ist ungültig: \(error)")
        }
    }()

    init(data: Data) throws {
        struct File: Decodable {
            let categories: [ItemCategory]
            let items: [CatalogItem]
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        self.init(categories: file.categories, items: file.items)
    }

    init(categories: [ItemCategory], items: [CatalogItem]) {
        self.categories = categories
        self.items = items
        itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        rankByID = Dictionary(items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        categoriesByID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        categoryOrder = Dictionary(categories.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var idByTerm: [String: String] = [:]
        var termsByID: [String: [String]] = [:]
        for item in items {
            let terms = ([item.name] + item.aliases).map(Self.normalize)
            termsByID[item.id] = terms
            // Der Name eines Artikels gewinnt gegen den gleichlautenden Alias eines anderen.
            for term in terms where idByTerm[term] == nil { idByTerm[term] = item.id }
        }
        for item in items { idByTerm[Self.normalize(item.name)] = item.id }
        self.idByTerm = idByTerm
        self.termsByID = termsByID
    }

    func item(id: String) -> CatalogItem? { itemsByID[id] }

    /// Platz in der Startsortierung; Unbekanntes sortiert ans Ende.
    func rank(of id: String?) -> Int {
        id.flatMap { rankByID[$0] } ?? Int.max
    }

    /// Unbekannte Kategorien fallen auf „Sonstiges" zurück, damit kein Artikel aus der Liste fällt.
    func category(id: String) -> ItemCategory {
        if id == Self.offersCategory.id { return Self.offersCategory }
        return categoriesByID[id] ?? categoriesByID[Self.fallbackCategoryID]
            ?? ItemCategory(id: Self.fallbackCategoryID, name: "Sonstiges", symbol: "basket")
    }

    /// Platz der Kategorie in der Laufreihenfolge.
    func order(ofCategory id: String) -> Int {
        if id == Self.offersCategory.id { return -1 }
        return categoryOrder[id] ?? categoryOrder[Self.fallbackCategoryID] ?? Int.max
    }

    /// Exakter Treffer auf Name oder Alias, unabhängig von Groß-/Kleinschreibung und Umlauten.
    func match(_ text: String) -> CatalogItem? {
        idByTerm[Self.normalize(text)].flatMap { itemsByID[$0] }
    }

    /// Wie gut `query` (bereits normalisiert) zum Artikel passt: 0 = beginnt so, 1 = ein Wort beginnt so,
    /// 2 = enthält es, nil = kein Treffer.
    func matchQuality(of id: String, normalizedQuery query: String) -> Int? {
        termsByID[id]?.compactMap { Self.matchQuality(term: $0, query: query) }.min()
    }

    static func matchQuality(term: String, query: String) -> Int? {
        if term.hasPrefix(query) { return 0 }
        if term.split(whereSeparator: { $0 == " " || $0 == "-" }).contains(where: { $0.hasPrefix(query) }) { return 1 }
        if term.contains(query) { return 2 }
        return nil
    }

    /// Kleinschreibung, Umlaute und Akzente gefaltet (ö → o, ß → ss), Leerraum zusammengezogen.
    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Schlüssel eines Artikels, der nicht im Katalog steht.
    static func freeTextKey(_ name: String) -> String {
        "frei:" + normalize(name)
    }
}
