import Foundation

/// Die Filialangebote von Lidl, gelesen über marktguru.de.
///
/// Lidl selbst veröffentlicht sie nur als Prospekt aus Bildern; strukturiert stehen auf lidl.de bloß
/// der Onlineshop und Dauerpreise. Das Prospektportal Marktguru zerlegt den Prospekt in einzelne
/// Angebote mit Preis, Zeitraum und Kategorie. Seine Website holt sie aus einer Schnittstelle und
/// bringt die Schlüssel dafür in jeder Seite mit; die App macht es genauso und liest sie jedes Mal neu.
///
/// Inoffiziell wie die anderen Quellen. Fällt sie aus, vermerkt `OfferStore` nur Lidl als nicht erreichbar.
nonisolated enum LidlOffers {
    /// Marktguru verlangt eine Postleitzahl. Es ist die, die seine Website ohne Standort nimmt
    /// (Berlin): die App verrät nicht, wo sie benutzt wird. Der Prospekt ist fast überall gleich.
    private static let zipCode = "10178"
    private static let apiURL = URL(string: "https://api.marktguru.de/api/v1/offers/search")!
    private static let pageSize = 1000

    @concurrent
    static func offers(now: Date) async throws -> [Offer] {
        let keys = try keys(in: try await OfferStore.download(Market.lidl.pageURL))
        var items: [Item] = []
        for page in 0..<5 {
            var components = URLComponents(url: apiURL, resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "as", value: "web"),
                URLQueryItem(name: "q", value: "lidl"),
                URLQueryItem(name: "allowedRetailers", value: "lidl"),
                URLQueryItem(name: "zipCode", value: zipCode),
                URLQueryItem(name: "limit", value: String(pageSize)),
                URLQueryItem(name: "offset", value: String(page * pageSize)),
            ]
            var request = URLRequest(url: components.url!, timeoutInterval: 30)
            request.setValue(keys.api, forHTTPHeaderField: "x-apikey")
            request.setValue(keys.client, forHTTPHeaderField: "x-clientkey")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            let result = try JSONDecoder().decode(Response.self, from: data)
            items += result.results.compactMap(\.value)
            guard (page + 1) * pageSize < result.totalResults ?? 0 else { break }
        }
        return try offers(from: items, now: now, calendar: .current)
    }

    static func keys(in html: String) throws -> (api: String, client: String) {
        guard let api = html.firstMatch(of: /"apiKey":"([^"]+)"/)?.1,
              let client = html.firstMatch(of: /"clientKey":"([^"]+)"/)?.1
        else { throw OfferParser.Failure.unexpectedPage("Lidl: Schlüssel fehlen") }
        return (String(api), String(client))
    }

    // MARK: Antwort

    private struct Response: Decodable {
        let results: [Lenient<Item>]
        let totalResults: Int?
    }

    private struct Item: Decodable {
        struct Named: Decodable { let name: String }
        struct Unit: Decodable { let shortName: String? }
        struct Advertiser: Decodable { let uniqueName: String? }
        struct Category: Decodable {
            let id: Int
            let parentId: Int?
        }
        struct Validity: Decodable {
            let from: String
            let to: String
        }

        let id: Int
        let product: Named
        let brand: Named?
        let description: String?
        let price: Double
        let oldPrice: Double?
        /// Der Preis je `unit`.
        let referencePrice: Double?
        let unit: Unit?
        /// Der Preis gilt nur mit der App „Lidl Plus" (Schreibweise der Schnittstelle).
        let requiresLoyalityMembership: Bool?
        let validityDates: [Validity]
        let categories: [Category]
        let advertisers: [Advertiser]
    }

    static func parse(_ data: Data, now: Date, calendar: Calendar = .current) throws -> [Offer] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return try offers(from: response.results.compactMap(\.value), now: now, calendar: calendar)
    }

    private static func offers(from items: [Item], now: Date, calendar: Calendar) throws -> [Offer] {
        let horizon = horizon(now: now, calendar: calendar)
        var found: [(section: Section, offer: Offer)] = []
        var seen: Set<Int> = []
        for item in items where item.advertisers.contains(where: { $0.uniqueName == "lidl" }) {
            let text = cleaned(item.description ?? "")
            guard !text.localizedStandardContains("nur online"), let section = section(of: item, text: text),
                  let validity = item.validityDates.first,
                  let from = try? Date(validity.from, strategy: .iso8601),
                  let until = try? Date(validity.to, strategy: .iso8601),
                  from < horizon, seen.insert(item.id).inserted
            else { continue }
            let price = cents(item.price)
            let brand = item.brand.map { cleaned($0.name) }
            found.append((section, Offer(
                id: "lidl:\(item.id)",
                market: .lidl,
                name: cleaned(item.product.name),
                // So heißt bei Marktguru alles ohne Marke.
                brand: brand?.hasPrefix("thisisnobrand") == true ? nil : brand,
                detail: detail(text, item: item),
                price: price,
                regularPrice: regularPrice(text, item: item).flatMap { $0 > price ? $0 : nil },
                discount: plusHint(text, item: item),
                imageURL: URL(string: "https://cdn.marktguru.de/api/v1/offers/\(item.id)/images/default/0/large.jpg"),
                validFrom: from,
                validUntil: until,
                category: section.title,
                origin: text.firstMatch(of: originPattern).map { $0.1.replacingOccurrences(of: "/ ", with: "/") },
                fixedCategoryID: section.categoryID
            )))
        }
        guard !found.isEmpty else { throw OfferParser.Failure.unexpectedPage("Lidl: keine Angebote gefunden") }
        // Marktguru liefert keine brauchbare Reihenfolge: Rubriken im Laufweg, darin nach Name.
        return found.sorted {
            if $0.section != $1.section { return $0.section.rawValue < $1.section.rawValue }
            return $0.offer.name.localizedStandardCompare($1.offer.name) == .orderedAscending
        }.map(\.offer)
    }

    /// Bis hierhin beginnende Angebote zählen: Ende der laufenden Woche, sonntags schon der nächsten.
    /// Marktguru kennt auch die Woche danach; „ab Mo" wäre dann nicht mehr eindeutig.
    private static func horizon(now: Date, calendar: Calendar) -> Date {
        var calendar = calendar
        calendar.firstWeekday = 2
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return calendar.dateInterval(of: .weekOfYear, for: tomorrow)?.end ?? .distantFuture
    }

    // MARK: Rubriken

    /// Die Rubriken der Ansicht im Laufweg der Liste.
    private enum Section: Int {
        case produce, bread, dairy, meat, fish, vegan, breakfast, pantry, frozen, drinks, alcohol, sweets,
             household, drugstore, pets, flowers, other

        var title: String? {
            switch self {
            case .produce: "Obst & Gemüse"
            case .bread: "Brot & Backwaren"
            case .dairy: "Kühlregal & Käse"
            case .meat: "Fleisch & Wurst"
            case .fish: "Fisch"
            case .vegan: "Vegan"
            case .breakfast: "Frühstück & Kaffee"
            case .pantry: "Vorrat"
            case .frozen: "Tiefkühl"
            case .drinks: "Getränke"
            case .alcohol: "Alkoholische Getränke"
            case .sweets: "Süßes & Snacks"
            case .household: "Haushalt"
            case .drugstore: "Drogerie"
            case .pets: "Tiernahrung"
            case .flowers: "Blumen & Pflanzen"
            case .other: nil
            }
        }

        /// Die Kategorie des Zettels; `nil`: `Offer.categoryID` entscheidet nach dem Namen.
        var categoryID: String? {
            switch self {
            case .produce: "obst-gemuese"
            case .bread: "brot"
            case .dairy: "kuehlregal"
            case .meat, .fish, .vegan: "fleisch-fisch-veggie"
            case .breakfast: "fruehstueck"
            case .pantry: "vorrat"
            case .frozen: "tiefkuehl"
            case .drinks, .alcohol: "getraenke"
            case .sweets: "suesses"
            case .household, .pets: "haushalt"
            case .drugstore: "drogerie"
            case .flowers, .other: nil
            }
        }
    }

    /// Kategorien von Marktguru, einzeln wo die Oberkategorie zu grob ist.
    private static let sectionsByCategory: [Int: Section] = [
        132: .vegan, 181: .dairy, 417: .household, 418: .household, 419: .household, 421: .household,
    ]

    private static let sectionsByParent: [Int: Section] = [
        101: .produce, 147: .produce, 149: .produce,
        23: .bread, 191: .bread,
        107: .dairy, 115: .dairy,
        103: .meat, 104: .meat,
        106: .fish,
        119: .breakfast, 187: .breakfast, 193: .breakfast, 473: .breakfast,
        16: .pantry, 108: .pantry, 110: .pantry, 112: .pantry, 113: .pantry, 116: .pantry, 174: .pantry,
        120: .frozen,
        69: .drinks,
        70: .alcohol, 363: .alcohol, 364: .alcohol, 454: .alcohol, 497: .alcohol,
        20: .sweets, 102: .sweets,
        415: .household,
        10: .drugstore, 137: .drugstore, 402: .drugstore,
        85: .pets, 91: .pets,
        53: .flowers,
    ]

    /// Die Rubrik eines Angebots; `nil` für alles, was nicht auf einen Einkaufszettel gehört.
    private static func section(of item: Item, text: String) -> Section? {
        let sections = item.categories.compactMap { sectionsByCategory[$0.id] ?? $0.parentId.flatMap { sectionsByParent[$0] } }
        // „Veganes" ist meist nur der Zusatz: vegane Schokolade steht bei den Süßigkeiten.
        let section = sections.first { $0 != .vegan } ?? sections.first
        // Nur bei Werkzeug, Mode, Geschirr und Blumen steht statt der Packung bloß dieser Verweis.
        let hasPackage = !text.hasPrefix("Details im Prospekt")
        switch section {
        case nil:
            guard hasPackage else { return nil }
            return text.contains("% vol") ? .alcohol : .other
        case .household, .drugstore:
            return hasPackage ? section : nil
        case .pantry, .meat, .fish, .vegan, .bread, .dairy:
            if text.localizedStandardContains("tiefgefroren") { return .frozen }
            return section == .pantry && text.localizedStandardContains("gekühlt") ? .dairy : section
        default:
            return section
        }
    }

    // MARK: Texte

    /// „Ursprung: Costa Rica/ Ecuador Klasse I": steht wie bei EDEKA über dem Namen, die Klasse entfällt.
    private static var originPattern: Regex<(Substring, Substring)> { /Ursprung: (.+?),? (?:Klasse|Qualität) I+\b\.?/ }

    private static func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

    /// Ohne weiche Trennstriche aus dem Prospekt, Leerraum zusammengezogen.
    private static func cleaned(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00AD}", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// „HINWEIS: MIT LIDL PLUS APP 17.99 €": ohne Preis gilt der des Angebots nur mit der App.
    private static func plusHint(_ text: String, item: Item) -> String? {
        if let price = text.firstMatch(of: /MIT LIDL PLUS APP (\d+)\.(\d{2}) €/) {
            return "Lidl Plus \(price.1),\(price.2) €"
        }
        return item.requiresLoyalityMembership == true || text.contains("MIT LIDL PLUS APP") ? "Lidl Plus" : nil
    }

    private static func regularPrice(_ text: String, item: Item) -> Int? {
        if let old = item.oldPrice, old > 0 { return cents(old) }
        // „Normalpreis: 17.49/kg" ist ein Kilopreis und kein Vergleich zum Preis der Packung.
        guard let match = text.firstMatch(of: /Normalpreis: (\d+)\.(\d{2})(\/kg)?/), match.3 == nil,
              let euros = Int(match.1), let cents = Int(match.2)
        else { return nil }
        return euros * 100 + cents
    }

    /// Packung und Grundpreis ohne das, was die Kachel schon anders zeigt.
    private static func detail(_ text: String, item: Item) -> String? {
        var text = text
        if text.hasPrefix("Details im Prospekt") { text = "" }
        text = text
            .replacing(/HINWEIS: MIT LIDL PLUS APP( \d+\.\d{2} €)?/, with: "")
            .replacing(originPattern, with: "")
            .replacing(/[;,]?\s*Normalpreis: \d+\.\d{2}( ?\/?kg)?/, with: "")
            .replacing(/(\d)\.(\d{2})\b/) { "\($0.1),\($0.2)" }
            .split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ;,"))
        var base: String?
        if let unit = item.unit?.shortName, ["kg", "l"].contains(unit), let reference = item.referencePrice,
           reference > 0, cents(reference) != cents(item.price) {
            base = "1 \(unit) = \(Offer.formatted(cents: cents(reference)))"
        }
        let detail = [text.isEmpty ? nil : text, base].compactMap(\.self).joined(separator: " · ")
        return detail.isEmpty ? nil : detail
    }
}
