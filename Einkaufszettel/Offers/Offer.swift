import Foundation

// Angebote der Woche aus den Märkten, in denen der Haushalt einkauft. Es gibt dafür keine offizielle
// Schnittstelle, siehe `OfferParser`, `EdekaAppAPI` und `LidlOffers`. Baut ein
// Markt seine Seite um, bleibt seine Angebotsliste leer; der Rest der App merkt davon nichts.

/// Ein Markt, dessen Angebote die App liest.
nonisolated enum Market: String, Codable, CaseIterable, Identifiable, Sendable {
    case aldi
    case edeka
    case lidl

    var id: Self { self }

    var name: String {
        switch self {
        case .aldi: "Aldi"
        case .edeka: "Edeka"
        case .lidl: "Lidl"
        }
    }

    /// Für Hinweise in den Zeilen der Liste.
    var shortName: String {
        switch self {
        case .aldi: "ALDI"
        case .edeka: "EDEKA"
        case .lidl: "LIDL"
        }
    }

    /// Zeigt der Markt freigestellte Produktfotos? Die von Lidl sind Ausschnitte aus dem Prospekt.
    var hasCutoutPhotos: Bool { self != .lidl }

    var pageURL: URL {
        switch self {
        case .aldi: URL(string: "https://www.aldi-nord.de/angebote.html")!
        case .edeka: URL(string: "https://edeka-bossat.de/angebote/")!
        // Nicht Lidl selbst, siehe `LidlOffers`.
        case .lidl: URL(string: "https://www.marktguru.de/r/lidl")!
        }
    }
}

/// Ein Angebot. Preise in Cent, damit nichts gerundet werden muss.
nonisolated struct Offer: Codable, Hashable, Identifiable, Sendable {
    /// Eindeutig über alle Märkte, z. B. `aldi:6115`.
    let id: String
    let market: Market
    let name: String
    let brand: String?
    /// Packung und Grundpreis, z. B. „1-kg-Schale · 1 kg = 1,39 €".
    let detail: String?
    let price: Int
    /// Der Preis ohne Angebot, falls der Markt ihn nennt.
    let regularPrice: Int?
    /// Etwa „-30 %".
    let discount: String?
    let imageURL: URL?
    /// Erster Tag (Tagesbeginn) und Ende des letzten Tags, in der Zeitzone des Geräts.
    let validFrom: Date?
    let validUntil: Date?
    /// Die Rubrik des Markts („Obst & Gemüse", „Molkerei & Käse"); fehlt bei der Bossat-Seite.
    var category: String? = nil
    /// Herkunft bei Obst und Gemüse („Frankreich"); nur aus der EDEKA-App.
    var origin: String? = nil
    /// Die Kategorie des Zettels, wenn die Quelle sie sicher kennt; sonst entscheidet `categoryID` nach Rubrik und Name.
    var fixedCategoryID: String? = nil

    /// Die Marke lesbar: ALDI schreibt sie in Großbuchstaben („BÄRENMARKE"), kurze wie „EDEKA" bleiben.
    var displayBrand: String? {
        brand.map { $0 == $0.uppercased() && $0.count > 5 ? $0.localizedCapitalized : $0 }
    }

    /// Der Name auf der Liste, mit Marke, damit es genau dieses Produkt ist („St. Albray Weichkäse").
    var itemName: String {
        guard let brand = displayBrand,
              !Catalog.normalize(name).contains(Catalog.normalize(brand))
        else { return name }
        return "\(brand) \(name)"
    }

    /// Passt das Angebot zur Suche? Jedes Wort muss in Name, Marke, Packung, Rubrik oder Herkunft
    /// vorkommen, Groß-/Kleinschreibung und Umlaute egal („kaese gouda" findet „Gouda-Käse").
    func matches(_ query: String) -> Bool {
        let words = Catalog.normalize(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let text = Catalog.normalize([name, brand, detail, category, origin].compactMap(\.self).joined(separator: " "))
        return words.allSatisfy { text.contains($0) }
    }

    func isOver(at now: Date) -> Bool {
        validUntil.map { $0 < now } ?? false
    }

    func hasStarted(at now: Date) -> Bool {
        validFrom.map { $0 <= now } ?? true
    }

    static func formatted(cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "EUR").locale(Locale(identifier: "de_DE")))
    }

    var formattedPrice: String { Self.formatted(cents: price) }

    /// „ab Mi." für Angebote, die erst später in der Woche beginnen; sonst nil.
    func startHint(at now: Date) -> String? {
        guard let validFrom, !hasStarted(at: now) else { return nil }
        return "ab " + validFrom.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "de_DE")))
    }
}

extension Offer {
    /// Schlüssel des Artikels auf der Liste: `angebot:<markt>:<Nummer beim Markt>`. Nicht der Name:
    /// verschiedene Angebote heißen oft gleich (zwei Sorten „Not M*lk Drink").
    var itemKey: String { "angebot:" + id }
}

nonisolated extension Offer {
    /// Die Kategorie des Zettels, in die das Angebot gehört. Eindeutige Rubriken des Markts gelten
    /// direkt. In gemischten („Haltbare Produkte", „Gourmet-Aktion") entscheidet zuerst der Name, dann
    /// die Rubrik; was danach unklar bleibt, steht unter „Sonstiges".
    var categoryID: String {
        if let fixedCategoryID { return fixedCategoryID }
        let section = Catalog.normalize(category ?? "")
        func first(_ rules: [(String, [String])], in text: String) -> String? {
            rules.first { $0.1.contains { text.contains($0) } }?.0
        }
        if let clear = first(Self.clearSections, in: section) { return clear }
        // Mit Leerzeichen an den Rändern, damit „ eis " nur als ganzes Wort trifft.
        let words = [brand, name].compactMap(\.self).joined(separator: " ").replacing(/[-\/,„“”()]/, with: " ")
        let text = " \(Catalog.normalize(words)) "
        return first(Self.nameRules, in: text)
            ?? first(Self.mixedSections, in: section)
            ?? first(Self.lateNameRules, in: text)
            ?? Catalog.fallbackCategoryID
    }

    // Alle Stichwörter so, wie `Catalog.normalize` schreibt: klein, ü → u, ß → ss.

    private static let clearSections: [(String, [String])] = [
        ("obst-gemuese", ["obst", "gemuse"]),
        ("kuehlregal", ["molkerei", "kase"]),
        ("tiefkuehl", ["tiefkuhl"]),
        ("getraenke", ["getrank"]),
        ("suesses", ["snack", "suss", "knabber", "nasch"]),
        ("haushalt", ["haushalt", "tier"]),
    ]

    private static let mixedSections: [(String, [String])] = [
        ("fleisch-fisch-veggie", ["fleisch", "fisch", "wurst"]),
        ("kuehlregal", ["gekuhlt"]),
        ("vorrat", ["haltbar", "grundnahrung", "vorrat"]),
        ("brot", ["brot", "geback"]),
        ("fruehstueck", ["fruhstuck"]),
        ("drogerie", ["drogerie", "kosmetik"]),
    ]

    /// Der erste Treffer zählt, deshalb „Fleischkäse" vor „Käse" und „Rinderbrühe" vor „Rind".
    private static let nameRules: [(String, [String])] = [
        ("haushalt", ["waschmittel", "weichspul", "toilettenpapier", "kuchenrolle", "spulmittel", "klarspul",
                      "reiniger", " wc ", "katzen", "hunde"]),
        ("tiefkuehl", ["tiefgefroren", "tiefkuhl", "iglo ", "frosta", "langnese", "coppenrath", "ristorante",
                       "steinofenpizza", "kroketten", "herzogin", " eis ", "zieneis", "dot cake"]),
        ("vorrat", ["bruhe", "suppe", "sauce", "eintopf", "thunfisch"]),
        ("fleisch-fisch-veggie", ["lachs", "garnele", "gambas", "filet", "forelle", "schinken", "wurst", "salami",
                                  "speck", "braten", " ente ", "entenbrust", " gans ", "gansebrust", "hahnchen",
                                  "pute", "rinder", " rind ", "schwein", "hackfleisch", " fleisch", "geniesserteller",
                                  "cevapcici", "vegetarisch", "vegan", "plant based", "tofu"]),
        ("fruehstueck", ["nutella", "konfiture", "marmelade", "aufstrich", "honig", "musli", "haferflocken",
                         "granola", "flakes"]),
        ("suesses", ["riegel", "schoko", "praline", "macarons", "konfekt", "keks", "chips"]),
        ("kuehlregal", ["kase", "milch", "m*lk", "butter", "joghurt", "quark", "sahne", "skyr", "margarine",
                        "mascarpone", "mozzarella", " eier ", "tortelli", "gnocchi", "antipasti", "tiramisu",
                        "bresso", "buko", "finello", "fruchtzwerge", "streichzart"]),
        ("brot", ["brot", "ciabatta", "baguette", "toast", "croissant", "zwieback"]),
    ]

    /// Nur ohne brauchbare Rubrik: „Tomaten" unter „Haltbare Produkte" sind eine Dose.
    private static let lateNameRules: [(String, [String])] = [
        ("getraenke", ["wein", " bier ", "pils", "sekt", "prosecco", "saft", "wasser", "limo", "cola"]),
        ("drogerie", ["shampoo", "seife", "zahn", "deo", "dusch"]),
        ("vorrat", [" tee ", "kaffee", "nudel", "reis ", "ol ", "bruschetta", "spargelspitzen", "preiselbeer"]),
        ("obst-gemuese", ["kartoffel", "tomate", "apfel", "paprika", "gurke", "salat", "beere", "dattel", "brokkoli",
                          "mohren", "zwiebel", "avocado", "mandarine", "orange", "zitrone", "kiwi", "mango"]),
    ]
}

nonisolated extension Offer {
    private static let alcoholSection = "Alkoholische Getränke"

    /// Die Rubrik in der Angebots-Ansicht: die des Markts, nur sind alkoholische Getränke immer eine
    /// eigene. EDEKA führt sie zusammen mit Wasser und Saft unter „Getränke".
    var displaySection: String? {
        guard let category, Catalog.normalize(category) == "getranke" else { return category }
        return isAlcoholic ? Self.alcoholSection : category
    }

    /// Nur für Getränke gedacht. Im Zweifel nein, dann bleibt das Angebot sichtbar.
    private var isAlcoholic: Bool {
        let words = [brand, name, detail].compactMap(\.self).joined(separator: " ").replacing(/[-\/,„“”()]/, with: " ")
        let text = " \(Catalog.normalize(words)) "
        func has(_ keys: [String]) -> Bool { keys.contains { text.contains($0) } }
        if has(["% vol"]) { return true }
        if has(["wasser", "saft", "nektar", "limo ", "limonade", "cola", "spezi ", "fanta", "sprite", "energy",
                "brause", "eistee", "schorle", "sirup"]) { return false }
        // Wein, Sekt und Schnaps verraten sich oft nur durch die Flasche.
        return has(["bier ", "pils", "radler", " hell ", "weizen", "kolsch", "corona", "heineken", "wein", "sekt",
                    "prosecco", "champagne", "cremant", "aperit", "whisk", "vodka", "wodka", " rum ", " gin ",
                    "likor", "0 7 l flasche", "0 75 l flasche"])
    }

    /// Rubriken, die der Haushalt fast nie braucht, sind beim Öffnen eingeklappt: Alkohol, Fleisch,
    /// Kosmetik, Tiernahrung.
    static func startsCollapsed(section title: String) -> Bool {
        let title = Catalog.normalize(title)
        return ["alkoholisch", "fleisch", "wurst", "kosmetik", "tiernahrung", "tierbedarf", "tierfutter"].contains { title.contains($0) }
    }
}

extension Market {
    /// Der Markt eines Artikels aus der Angebotsliste, sonst `nil`.
    init?(itemKey key: String) {
        let parts = key.split(separator: ":", maxSplits: 2)
        guard parts.count == 3, parts[0] == "angebot", let market = Market(rawValue: String(parts[1])) else { return nil }
        self = market
    }
}
