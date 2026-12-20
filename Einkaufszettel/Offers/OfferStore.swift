import Foundation
import Observation

/// Hält die Angebote der Märkte: lädt sie höchstens alle paar Stunden neu und merkt sie sich nur auf
/// diesem Gerät (sie gehen nicht durch iCloud). Fällt ein Markt aus, bleiben seine letzten Angebote
/// stehen, solange sie gelten.
@Observable
final class OfferStore {
    /// So alt dürfen die Angebote werden, bevor die App beim Start neu lädt.
    static let maximumAge: TimeInterval = 6 * 3600

    private(set) var offers: [Offer] = []
    private(set) var updatedAt: Date?
    /// Märkte, deren Seite beim letzten Laden nicht zu lesen war.
    private(set) var failedMarkets: Set<Market> = []
    private(set) var isLoading = false

    /// Angebot → Katalog-Artikel, siehe `OfferMatcher`.
    private var catalogIDs: [String: String] = [:]
    private var offersByCatalogID: [String: [Offer]] = [:]
    private var offersByName: [String: [Offer]] = [:]

    private let cacheURL: URL?
    private let fetch: @Sendable (URL) async throws -> String
    /// Der ganze Prospekt aus der Schnittstelle der EDEKA-App; `nil`: nur die Bossat-Seite.
    private let edekaApp: (@Sendable (Date) async throws -> [Offer])?
    private let matcher = OfferMatcher(catalog: .bundled)
    var now: () -> Date = { Date() }

    private struct Cache: Codable {
        let updatedAt: Date
        let offers: [Offer]
    }

    init(
        cacheURL: URL? = OfferStore.defaultCacheURL,
        fetch: @escaping @Sendable (URL) async throws -> String = OfferStore.download,
        edekaApp: (@Sendable (Date) async throws -> [Offer])? = OfferStore.defaultEdekaApp
    ) {
        self.cacheURL = cacheURL
        self.fetch = fetch
        self.edekaApp = edekaApp
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            apply(cache.offers)
            updatedAt = cache.updatedAt
        }
    }

    nonisolated static var defaultEdekaApp: (@Sendable (Date) async throws -> [Offer])? {
        guard EdekaAppAPI.isConfigured else { return nil }
        return { now in try await EdekaAppAPI.offers(now: now) }
    }

    nonisolated static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            // Neuer Name, wenn sich das Format ändert (3: mit Rubrik und Herkunft).
            .appending(path: "Angebote-3.json")
    }

    @concurrent
    nonisolated static func download(_ url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("de-DE,de;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Laden

    /// Lädt neu, wenn noch nichts da ist, der Stand zu alt ist oder von einem anderen Tag stammt.
    func refreshIfNeeded() async {
        if let updatedAt, now().timeIntervalSince(updatedAt) < Self.maximumAge,
           Calendar.current.isDate(updatedAt, inSameDayAs: now()) {
            return
        }
        await refresh()
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let now = now()
        let results = await withTaskGroup(of: (Market, [Offer]?).self) { group in
            for market in Market.allCases {
                group.addTask { [fetch, edekaApp] in
                    let offers = try? await Self.load(market, fetch: fetch, edekaApp: edekaApp, now: now)
                    return (market, offers)
                }
            }
            var results: [Market: [Offer]?] = [:]
            for await (market, offers) in group { results[market] = offers }
            return results
        }
        var merged: [Offer] = []
        var failed: Set<Market> = []
        for market in Market.allCases {
            if let fresh = results[market] ?? nil {
                merged += fresh
            } else {
                failed.insert(market)
                merged += offers.filter { $0.market == market }
            }
        }
        failedMarkets = failed
        // Ganz ohne Erfolg zählt der Versuch nicht: der nächste Start versucht es wieder.
        guard failed.count < Market.allCases.count else { return }
        apply(merged)
        updatedAt = now
        save()
    }

    @concurrent
    nonisolated private static func load(
        _ market: Market,
        fetch: @Sendable (URL) async throws -> String,
        edekaApp: (@Sendable (Date) async throws -> [Offer])?,
        now: Date
    ) async throws -> [Offer] {
        // Die App-Schnittstelle bringt den ganzen Prospekt; geht sie nicht, bleibt die Auswahl der Bossat-Seite.
        if market == .edeka, let edekaApp, let offers = try? await edekaApp(now), !offers.isEmpty {
            return offers
        }
        let html = try await fetch(market.pageURL)
        return try OfferParser.offers(for: market, html: html, now: now)
    }

    private func apply(_ offers: [Offer]) {
        let now = now()
        self.offers = offers.filter { !$0.isOver(at: now) }
        catalogIDs = [:]
        offersByCatalogID = [:]
        offersByName = [:]
        for offer in self.offers {
            if let id = matcher.catalogID(forOfferNamed: offer.name) {
                catalogIDs[offer.id] = id
                offersByCatalogID[id, default: []].append(offer)
            }
            offersByName[Catalog.normalize(offer.itemName), default: []].append(offer)
        }
    }

    private func save() {
        guard let cacheURL, let updatedAt else { return }
        let data = try? JSONEncoder().encode(Cache(updatedAt: updatedAt, offers: offers))
        try? data?.write(to: cacheURL, options: .atomic)
    }

    // MARK: Abfragen

    /// Die Angebote, die heute oder später in dieser Woche gelten.
    func current() -> [Offer] {
        let now = now()
        return offers.filter { !$0.isOver(at: now) }
    }

    func offers(in market: Market) -> [Offer] {
        current().filter { $0.market == market }
    }

    /// Der Katalog-Artikel, zu dem das Angebot passt.
    func catalogID(for offer: Offer) -> String? {
        catalogIDs[offer.id]
    }

    /// Die Angebote zu einem Artikel der Liste: über den Katalog-Artikel, bei Freitext über den
    /// Namen (so heißt ein Artikel, der aus einem Angebot ohne Katalog-Treffer entstand).
    func offers(forCatalogID catalogID: String?, name: String) -> [Offer] {
        let now = now()
        let found = catalogID.flatMap { offersByCatalogID[$0] } ?? offersByName[Catalog.normalize(name)] ?? []
        return found.filter { !$0.isOver(at: now) }
    }

    /// Die Märkte, bei denen es den Artikel gerade im Angebot gibt.
    func markets(forCatalogID catalogID: String?, name: String) -> Set<Market> {
        Set(offers(forCatalogID: catalogID, name: name).map(\.market))
    }
}
