import Foundation

// Angebote der Woche aus den Märkten, in denen der Haushalt einkauft. Es gibt dafür keine
// Schnittstelle: die App liest die öffentlichen Angebotsseiten (siehe `OfferParser`). Baut ein
// Markt seine Seite um, bleibt seine Angebotsliste leer; der Rest der App merkt davon nichts.

/// Ein Markt, dessen Angebote die App liest.
nonisolated enum Market: String, Codable, CaseIterable, Identifiable, Sendable {
    case aldi
    case edeka

    var id: Self { self }

    var name: String {
        switch self {
        case .aldi: "ALDI Nord"
        case .edeka: "EDEKA Bossat"
        }
    }

    /// Für Hinweise in den Zeilen der Liste.
    var shortName: String {
        switch self {
        case .aldi: "ALDI"
        case .edeka: "EDEKA"
        }
    }

    var pageURL: URL {
        switch self {
        case .aldi: URL(string: "https://www.aldi-nord.de/angebote.html")!
        case .edeka: URL(string: "https://edeka-bossat.de/angebote/")!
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

extension Market {
    /// Schlüssel eines Artikels aus der Angebotsliste: `angebot:<markt>:<normalisierter Name>`.
    /// Er trennt ihn von gleichnamigen Artikeln des Zettels und merkt sich den Markt.
    func itemKey(for name: String) -> String {
        "angebot:\(rawValue):" + Catalog.normalize(name)
    }

    /// Der Markt eines Artikels aus der Angebotsliste, sonst `nil`.
    init?(itemKey key: String) {
        let parts = key.split(separator: ":", maxSplits: 2)
        guard parts.count == 3, parts[0] == "angebot", let market = Market(rawValue: String(parts[1])) else { return nil }
        self = market
    }
}
