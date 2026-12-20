import Foundation

/// Die Angebote eines EDEKA-Markts aus der Schnittstelle, die auch die EDEKA-App nutzt: der ganze
/// Prospekt (rund 500 Angebote) statt der Auswahl auf der Bossat-Seite.
///
/// Inoffiziell. Die App meldet sich mit den Zugangsdaten an, die in der Android-App von EDEKA
/// stecken (gefunden von github.com/ByteSizedMarius/edekompile); sie weisen die App aus, keinen
/// Kunden. Sie stehen nicht im Repo, sondern in `Config/Secrets.xcconfig` und kommen über die
/// Info.plist in die App. Fehlen sie, tauscht EDEKA sie aus oder sperrt den Zugang, fällt
/// `OfferStore` auf die Bossat-Seite zurück.
nonisolated enum EdekaAppAPI {
    /// GLN des Markts: EDEKA Bossat, Heinrich-Böll-Straße 1, Bad Bentheim (edeka.de/maerkte/071117,
    /// dort als `market_gln` im Quelltext). Die Marktsuche der Schnittstelle verlangt ein EDEKA-Konto,
    /// deshalb steht die Nummer hier fest.
    static let marketGLN: String? = "4313708011176"

    static var isConfigured: Bool { marketGLN != nil && credentials != nil }

    /// Aus der Info.plist, dorthin aus `Config/Secrets.xcconfig`. Ohne die Datei bleibt dort
    /// ein leerer Wert stehen.
    private static let credentials: (id: String, secret: String)? = {
        func value(_ key: String) -> String? {
            let text = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            return text.isEmpty || text.hasPrefix("$(") ? nil : text
        }
        guard let id = value("EdekaClientID"), let secret = value("EdekaClientSecret") else { return nil }
        return (id, secret)
    }()

    private static let tokenURL = URL(string: "https://b2b-login.api.edeka/auth/realms/b2b/protocol/openid-connect/token")!
    private static let offersURL = URL(string: "https://b2c-gw.api.edeka/v2/offers/mobile")!
    private static let pageSize = 200

    enum Failure: Error {
        case notConfigured
        case badResponse(Int)
    }

    @concurrent
    static func offers(now: Date) async throws -> [Offer] {
        guard let marketGLN, let credentials else { throw Failure.notConfigured }
        let token = try await accessToken(credentials)
        var offers: [Offer] = []
        var page = 0
        while true {
            var components = URLComponents(url: offersURL, resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "marketGln", value: marketGLN),
                URLQueryItem(name: "size", value: String(pageSize)),
                URLQueryItem(name: "page", value: String(page)),
                // Ohne Sortierung antwortet die Schnittstelle nicht.
                URLQueryItem(name: "sortedByCategory", value: "true"),
            ]
            var request = URLRequest(url: components.url!, timeoutInterval: 30)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let response = try parse(try await load(request))
            offers += response.offers
            let total = response.totalCount ?? offers.count
            guard response.offers.count == pageSize, offers.count < total, page < 10 else { break }
            page += 1
        }
        return offers
    }

    private static func accessToken(_ credentials: (id: String, secret: String)) async throws -> String {
        var request = URLRequest(url: tokenURL, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = Data("\(credentials.id):\(credentials.secret)".utf8).base64EncodedString()
        request.setValue("Basic \(basic)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("grant_type=client_credentials".utf8)
        struct Token: Decodable { let access_token: String }
        return try JSONDecoder().decode(Token.self, from: try await load(request)).access_token
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.badResponse(http.statusCode)
        }
        return data
    }

    // MARK: Antwort

    private struct Response: Decodable {
        let offers: [Item]
        let totalCount: Int?
        let validFrom: String?
        let validTill: String?
    }

    private struct Item: Decodable {
        struct Price: Decodable { let rawValue: Double }
        struct Image: Decodable { let imageUrl: String? }

        let id: Int
        let title: String
        let price: Price?
        let descriptions: [String]?
        let validFrom: String?
        let validTill: String?
        let image: Image?
        let category: Category?

        struct Category: Decodable { let name: String? }
    }

    static func parse(_ data: Data, calendar: Calendar = .current) throws -> (offers: [Offer], totalCount: Int?) {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let offers = response.offers.compactMap { item -> Offer? in
            guard let price = item.price else { return nil }
            let detail = (item.descriptions ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "• ")) }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            let from = (item.validFrom ?? response.validFrom).flatMap { day($0, calendar: calendar) }
            let until = (item.validTill ?? response.validTill).flatMap { day($0, calendar: calendar) }
                .flatMap { calendar.date(byAdding: DateComponents(day: 1, second: -1), to: $0) }
            // „Frankreich - EDEKA Herzstücke - Kartoffeln Drillinge": vorn Herkunft und Marke, hinten das Produkt.
            let parts = item.title.components(separatedBy: " - ")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard let name = parts.last else { return nil }
            let origin = parts.count > 1 && countries.contains(parts[0]) ? parts[0] : nil
            let brands = parts.dropLast().dropFirst(origin == nil ? 0 : 1)
            return Offer(
                id: "edeka:\(item.id)",
                market: .edeka,
                name: name,
                brand: brands.isEmpty ? nil : brands.joined(separator: " · "),
                detail: detail.isEmpty ? nil : detail,
                price: Int((price.rawValue * 100).rounded()),
                regularPrice: nil,
                discount: nil,
                imageURL: item.image?.imageUrl.flatMap(URL.init(string:)),
                validFrom: from,
                validUntil: until,
                category: item.category?.name,
                origin: origin
            )
        }
        return (offers, response.totalCount)
    }

    /// Herkunftsländer, mit denen EDEKA Obst und Gemüse betitelt („Peru - Kulturheidelbeeren").
    private static let countries: Set<String> = [
        "Deutschland", "Niederlande", "Belgien", "Frankreich", "Italien", "Spanien", "Portugal", "Griechenland",
        "Österreich", "Polen", "Türkei", "Marokko", "Tunesien", "Ägypten", "Israel", "Südafrika", "Kenia",
        "Peru", "Chile", "Argentinien", "Brasilien", "Kolumbien", "Ecuador", "Costa Rica", "Mexiko",
        "Dominikanische Republik", "Honduras", "Indien", "Neuseeland", "EU", "Nicht-EU",
    ]

    private static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
