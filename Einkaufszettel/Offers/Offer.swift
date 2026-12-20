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

/// Ordnet Angebote den Artikeln des Katalogs zu („Kleine Speisekartoffeln" → Kartoffeln).
///
/// Ein Katalog-Name oder Alias passt, wenn er als ganzes Wort im Angebot steht oder ein Wort auf ihn
/// endet: im Deutschen steht das Grundwort hinten („Cherryrispentomaten" sind Tomaten). Bei
/// Bindestrich-Wörtern zählt nur der letzte Teil („Apfel-Rotkohl" ist Rotkohl, kein Apfel). Ganze
/// Wörter schlagen Wortenden, längere Begriffe kürzere. Das trifft nicht immer (Fleischsalat ist
/// kein Salat), reicht aber für einen Hinweis.
nonisolated struct OfferMatcher: Sendable {
    private struct Term: Sendable {
        let words: [String]
        let catalogID: String
    }

    private let terms: [Term]

    /// Aliasse, die nur eine Marke nennen: „Alpro" ist im Katalog Hafermilch, im Angebot aber oft
    /// Soja-Joghurt, „Mutti" sind dort auch Tomatenmark und Pesto.
    static let brandAliases: Set<String> = ["alpro", "oatly", "barista", "mutti", "zewa", "tempo", "tempos", "nimm2"]

    init(catalog: Catalog) {
        terms = catalog.items.flatMap { item in
            ([item.name] + item.aliases).map { Term(words: Self.words(in: $0), catalogID: item.id) }
        }
        .filter { !$0.words.isEmpty && !($0.words.count == 1 && Self.brandAliases.contains($0.words[0])) }
    }

    func catalogID(forOfferNamed name: String) -> String? {
        let words = Self.words(in: name)
        let heads = Self.heads(in: name)
        guard !words.isEmpty else { return nil }
        let text = " " + words.joined(separator: " ") + " "
        var best: (score: Int, id: String)?
        for term in terms {
            let length = term.words.joined(separator: " ").count
            let score: Int?
            if term.words.count > 1 {
                score = text.contains(" " + term.words.joined(separator: " ") + " ") ? 2000 + length : nil
            } else {
                let word = term.words[0]
                if heads.contains(word) {
                    score = 1000 + length
                } else if word.count >= 4, heads.contains(where: { $0.hasSuffix(word) }) {
                    score = length
                } else {
                    score = nil
                }
            }
            if let score, score > best?.score ?? -1 { best = (score, term.catalogID) }
        }
        return best?.id
    }

    /// Alle Wörter, normalisiert wie im Katalog.
    static func words(in text: String) -> [String] {
        Catalog.normalize(text)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    /// Die Wörter, die das Angebot benennen: bei „Apfel-Rotkohl" nur „rotkohl".
    private static func heads(in text: String) -> [String] {
        Catalog.normalize(text)
            .split(whereSeparator: { $0.isWhitespace || $0 == "/" })
            .compactMap { chunk in
                chunk.split(whereSeparator: { $0 == "-" }).last.flatMap { last in
                    let word = String(last.filter { $0.isLetter || $0.isNumber })
                    return word.isEmpty ? nil : word
                }
            }
    }
}
