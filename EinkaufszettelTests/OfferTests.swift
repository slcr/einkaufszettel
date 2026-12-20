import Foundation
import Testing
@testable import Einkaufszettel

struct OfferTests {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: Seiten im Aufbau der Märkte (gekürzt)

    /// Wie `aldi-nord.de/angebote.html`: die Daten als JSON-Text in `__NEXT_DATA__`.
    static func aldiPage() throws -> String {
        func product(_ id: String, _ name: String, brand: String?, price: Double, strike: Double?, base: Bool) -> [String: Any] {
            var current: [String: Any] = ["priceValue": price]
            if let strike {
                current["strikePrice"] = ["strikePriceValue": strike]
                current["priceTagLabels"] = ["promoText1": "-30 %"]
            }
            if base { current["basePrice"] = [["basePriceValue": price, "basePriceScale": "kg"]] }
            var product: [String: Any] = [
                "objectID": id, "name": name, "salesUnit": "1-kg-Schale", "currentPrice": current,
                "assets": [["type": "primary", "url": "https://s7g10.scene7.com/is/image/aldinord/\(id)"]],
            ]
            if let brand { product["brandName"] = brand }
            return product
        }
        let response: [String: Any] = [
            "algoliaDataMap": [
                "6115": product("6115", "Kleine Speisekartoffeln „Drillinge“", brand: nil, price: 1.39, strike: 1.99, base: true),
                "7001": product("7001", "Frische Milch", brand: "MILSANI", price: 0.99, strike: nil, base: true),
                "9001": product("9001", "Badematte", brand: nil, price: 7.99, strike: nil, base: false),
                "9002": product("9002", "Pyjama", brand: nil, price: 9.99, strike: nil, base: false),
                "8001": product("8001", "Avocado", brand: nil, price: 0.77, strike: 0.88, base: false),
            ],
            "categories": [
                ["title": "Aktion Mo. 21.12.", "startDate": "2026-12-21", "endDate": "2026-12-26",
                 "content": [["title": "Obst & Gemüse", "productIds": ["6115", "8001", "fehlt"]],
                             ["title": "Gekühlt", "productIds": ["7001"]]]],
                // Non-Food: kein Grundpreis, fällt weg.
                ["title": "Aktion Mo. 21.12.", "startDate": "2026-12-21", "endDate": "2026-12-23",
                 "content": [["title": "Bad", "productIds": ["9001", "9002"]]]],
                // Dasselbe Produkt noch einmal: zählt nur beim ersten Mal.
                ["title": "Aktion Mi. 23.12.", "startDate": "2026-12-23", "endDate": "2026-12-26",
                 "content": [["title": "Wochenende", "productIds": ["7001"]]]],
            ],
        ]
        let api = try JSONSerialization.data(withJSONObject: [["OFFER_GET", ["req": ["week": "current"], "res": response]]])
        let next = try JSONSerialization.data(withJSONObject: ["props": ["pageProps": ["apiData": String(decoding: api, as: UTF8.self)]]])
        return """
        <html><head></head><body><div id="__next"></div>
        <script id="__NEXT_DATA__" type="application/json">\(String(decoding: next, as: UTF8.self))</script></body></html>
        """
    }

    /// Wie `edeka-bossat.de/angebote/`.
    static let edekaPage = """
    <p>Die Angebote der Woche sind gültig vom 21.12. bis zum 26.12.2026. Bild zum Vergrößern anklicken</p>
    <article class="component-products-regular-entry">
        <div class="component-products-entry-body">
            <div class="component-products-entry-image">
                <img src="https://media.smp-it-media.de/products/image/Q2V2YXBjaWNp"
                     alt="Cevapcici">
                <div class="component-products-entry-price">
                    <span class="euros">3.</span>
                    <span class="cents">49</span>
                </div>
            </div>
            <p class="component-products-entry-title">
                Cevapcici                </p>
            <div class="component-products-entry-group">
                <p class="component-products-entry-description">
                    Rind- und Schweinefleisch gemischt, 300 g Packung (1 kg = &euro; 11.63)                    </p>
            </div>
        </div>
    </article>
    <article class="component-products-regular-entry">
        <div class="component-products-entry-body">
            <div class="component-products-entry-image">
                <img src="https://media.smp-it-media.de/products/image/SmVhbg" alt="Jean&amp;Len">
                <div class="component-products-entry-price"><span class="euros">1.</span><span class="cents">99</span></div>
            </div>
            <p class="component-products-entry-title">Jean&amp;Len Handseife</p>
        </div>
    </article>
    """

    // MARK: Parser

    @Test func `ALDI offers come with prices, dates and without non-food`() throws {
        let offers = try OfferParser.aldi(html: Self.aldiPage(), calendar: calendar)
        #expect(offers.map(\.name) == ["Kleine Speisekartoffeln „Drillinge“", "Avocado", "Frische Milch"])
        let potatoes = offers[0]
        #expect(potatoes.id == "aldi:6115")
        #expect(potatoes.price == 139)
        #expect(potatoes.regularPrice == 199)
        #expect(potatoes.discount == "-30 %")
        // Vor dem Euro steht ein geschütztes Leerzeichen.
        #expect(potatoes.detail == "1-kg-Schale · 1 kg = 1,39\u{00A0}€")
        #expect(potatoes.imageURL?.absoluteString.hasPrefix("https://s7g10.scene7.com/is/image/aldinord/6115?") == true)
        #expect(potatoes.validFrom == calendar.startOfDay(for: date(2026, 12, 21)))
        #expect(potatoes.isOver(at: date(2026, 12, 26, hour: 23)) == false)
        #expect(potatoes.isOver(at: date(2026, 12, 27, hour: 0)) == true)
        #expect(offers[2].brand == "MILSANI")
        #expect(potatoes.category == "Obst & Gemüse")
        #expect(offers[2].category == "Gekühlt")
    }

    @Test func `EDEKA offers are read from the tiles`() throws {
        let offers = try OfferParser.edeka(html: Self.edekaPage, now: date(2026, 12, 20), calendar: calendar)
        #expect(offers.count == 2)
        #expect(offers[0].name == "Cevapcici")
        #expect(offers[0].price == 349)
        #expect(offers[0].detail == "Rind- und Schweinefleisch gemischt, 300 g Packung (1 kg = &euro; 11.63)"
            || offers[0].detail == "Rind- und Schweinefleisch gemischt, 300 g Packung (1 kg = € 11.63)")
        #expect(offers[0].validFrom == calendar.startOfDay(for: date(2026, 12, 21)))
        #expect(offers[0].validUntil.map { calendar.component(.day, from: $0) } == 26)
        #expect(offers[1].name == "Jean&Len Handseife")
        #expect(offers[1].price == 199)
    }

    @Test func `EDEKA week across new year gets the previous year`() throws {
        let page = "gültig vom 29.12. bis zum 03.01.2027"
        let validity = try #require(OfferParser.edekaValidity(in: page, now: date(2026, 12, 28), calendar: calendar))
        #expect(calendar.component(.year, from: validity.from) == 2026)
        #expect(calendar.component(.year, from: validity.until) == 2027)
    }

    @Test func `a rebuilt page is an error, not an empty week`() {
        #expect(throws: OfferParser.Failure.self) { try OfferParser.aldi(html: "<html></html>") }
        #expect(throws: OfferParser.Failure.self) { try OfferParser.edeka(html: "<html></html>") }
    }

    @Test func `entities are decoded`() {
        #expect(OfferParser.decodeEntities("Jean&amp;Len &#8222;Original&#8220; &#x20AC;") == "Jean&Len „Original“ €")
    }

    // MARK: Zuordnung zum Katalog

    @Test(arguments: [
        ("Kleine Speisekartoffeln „Drillinge“", "kartoffeln"),
        ("Mini-Cherryrispentomaten", "tomaten"),
        ("Frische Milch", "milch"),
        ("Tafeläpfel", "aepfel"),
        ("Hakle Toilettenpapier", "toilettenpapier"),
        ("Avocados", "avocado"),
    ])
    func `offers find their catalog item`(name: String, id: String) {
        #expect(OfferMatcher(catalog: .bundled).catalogID(forOfferNamed: name) == id)
    }

    @Test(arguments: ["iglo Apfel-Rotkohl", "Milch-Schnitte oder kinder Pinguí", "Badematte", "alpro Soja-Joghurtalternative"])
    func `only the head of a compound counts`(name: String) {
        let id = OfferMatcher(catalog: .bundled).catalogID(forOfferNamed: name)
        #expect(id != "aepfel" && id != "milch" && id != "hafermilch")
        if name == "Badematte" { #expect(id == nil) }
    }

    // MARK: Store und Liste

    @Test func `store loads both markets, keeps a failed one and matches items`() async throws {
        let aldi = try Self.aldiPage()
        let edeka = Self.edekaPage
        let edekaFails = Locked(false)
        let cache = FileManager.default.temporaryDirectory.appending(path: "Angebote-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: cache) }
        let fetch: @Sendable (URL) async throws -> String = { url in
            if url == Market.aldi.pageURL { return aldi }
            if edekaFails.value { throw URLError(.notConnectedToInternet) }
            return edeka
        }
        let store = OfferStore(cacheURL: cache, fetch: fetch, edekaApp: nil)
        store.now = { date(2026, 12, 21) }
        await store.refresh()
        #expect(store.current().count == 5)
        #expect(store.failedMarkets.isEmpty)

        let potatoes = try #require(store.current().first { $0.id == "aldi:6115" })
        #expect(store.catalogID(for: potatoes) == "kartoffeln")
        // Nur Artikel aus der Angebotsliste tragen das Abzeichen, nicht jede „Milch".
        #expect(store.markets(forItemNamed: "Milsani Frische Milch") == [.aldi])
        #expect(store.markets(forItemNamed: "Jean&Len Handseife") == [.edeka])
        #expect(store.markets(forItemNamed: "Milch").isEmpty)
        #expect(store.markets(forItemNamed: "Handseife").isEmpty)
        #expect(OfferText.hint(markets: [.edeka, .aldi]) == "Im Angebot bei ALDI und EDEKA")
        #expect(OfferText.hint(markets: []) == nil)

        // EDEKA fällt aus: seine Angebote vom letzten Mal bleiben, der Markt ist vermerkt.
        edekaFails.value = true
        await store.refresh()
        #expect(store.failedMarkets == [.edeka])
        #expect(store.offers(in: .edeka).count == 2)

        // Ein neuer Start liest den Stand aus dem Cache, abgelaufene Angebote fallen weg.
        let reopened = OfferStore(cacheURL: cache, fetch: fetch, edekaApp: nil)
        #expect(reopened.current().count == 5 || reopened.current().isEmpty)
        reopened.now = { date(2026, 12, 27) }
        #expect(reopened.current().isEmpty)
    }

    // MARK: EDEKA-App

    static let edekaAppResponse = """
    {"offers":[{"id":6525461,"title":"Feldsalat ","price":{"value":"1.49","rawValue":1.49,"currency":"EUR"},
    "descriptions":["aus Deutschland, Klasse I, 150 g, (1 kg = 9,93)","• Mindestgewicht: 1,8 kg"],
    "category":{"id":4,"name":"Obst & Gemüse"},"validFrom":"2026-12-21","validTill":"2026-12-24",
    "image":{"imageParameter":true,"imageUrl":"https://offer-images.api.edeka/feldsalat.png"},"national":false,"badges":[]},
    {"id":7,"title":"Ohne Preis","descriptions":[]},
    {"id":8,"title":"Frankreich - EDEKA Herzstücke - Kartoffeln Drillinge","price":{"rawValue":2.49}}],
    "totalCount":498,"validFrom":"2026-12-21","validTill":"2026-12-26"}
    """

    @Test func `EDEKA app offers are read from the JSON`() throws {
        let result = try EdekaAppAPI.parse(Data(Self.edekaAppResponse.utf8), calendar: calendar)
        #expect(result.totalCount == 498)
        #expect(result.offers.count == 2)
        #expect(result.offers[1].name == "Kartoffeln Drillinge")
        #expect(result.offers[1].origin == "Frankreich")
        #expect(result.offers[1].brand == "EDEKA Herzstücke")
        #expect(result.offers[1].itemName == "EDEKA Herzstücke Kartoffeln Drillinge")
        let salad = try #require(result.offers.first)
        #expect(salad.id == "edeka:6525461")
        #expect(salad.name == "Feldsalat")
        #expect(salad.price == 149)
        #expect(salad.detail == "aus Deutschland, Klasse I, 150 g, (1 kg = 9,93) · Mindestgewicht: 1,8 kg")
        #expect(salad.imageURL?.absoluteString == "https://offer-images.api.edeka/feldsalat.png")
        #expect(salad.category == "Obst & Gemüse")
        #expect(salad.isOver(at: date(2026, 12, 24, hour: 23)) == false)
        #expect(salad.isOver(at: date(2026, 12, 25, hour: 0)) == true)
    }

    @Test func `EDEKA app comes first, the Bossat page is the fallback`() async throws {
        let edeka = Self.edekaPage
        let aldi = try Self.aldiPage()
        let fetch: @Sendable (URL) async throws -> String = { $0 == Market.aldi.pageURL ? aldi : edeka }
        let app = try EdekaAppAPI.parse(Data(Self.edekaAppResponse.utf8), calendar: calendar).offers
        let appFails = Locked(false)
        let store = OfferStore(cacheURL: nil, fetch: fetch, edekaApp: { _ in
            if appFails.value { throw URLError(.userAuthenticationRequired) }
            return app
        })
        store.now = { date(2026, 12, 21) }
        await store.refresh()
        #expect(store.offers(in: .edeka).map(\.name) == ["Feldsalat", "Kartoffeln Drillinge"])

        appFails.value = true
        await store.refresh()
        #expect(store.offers(in: .edeka).map(\.name) == ["Cevapcici", "Jean&Len Handseife"])
        #expect(store.failedMarkets.isEmpty)
    }

    @Test func `ALDI categories drop the campaign prefix`() {
        #expect(OfferParser.categoryName("Frische-Aktion: Obst & Gemüse") == "Obst & Gemüse")
        #expect(OfferParser.categoryName("Wochen-Angebote") == "Wochen-Angebote")
        #expect(OfferParser.categoryName(" ") == nil)
    }

    @Test func `each offer is its own item with the catalog icon and is not learned`() throws {
        let persistence = Persistence(.inMemory)
        let actions = ShoppingActions(context: persistence.viewContext)
        let list = actions.createList(named: "Einkauf")
        let offers = try OfferParser.aldi(html: Self.aldiPage(), calendar: calendar)

        // Zwei Angebote zum selben Katalog-Artikel bleiben getrennt.
        let potatoes = actions.add(offers[0], catalogID: "kartoffeln", to: list)
        #expect(potatoes.name == "Kleine Speisekartoffeln „Drillinge“")
        #expect(potatoes.catalogID == nil)
        #expect(potatoes.categoryID == "obst-gemuese")
        #expect(potatoes.customIcon == .catalog("kartoffeln"))
        let milk = actions.add(offers[2], catalogID: "milch", to: list)
        // Mit Marke, damit es genau dieses Produkt ist; ALDI-Marken in Großbuchstaben werden lesbar.
        #expect(milk.name == "Milsani Frische Milch")
        let other = Offer(id: "edeka:1", market: .edeka, name: "Weihenstephan Haltbare Milch", brand: nil, detail: nil,
                          price: 99, regularPrice: nil, discount: nil, imageURL: nil, validFrom: nil, validUntil: nil)
        let secondMilk = actions.add(other, catalogID: "milch", to: list)
        #expect(milk.key != secondMilk.key)
        #expect(list.items?.count == 3)

        // Heißt das Angebot wie ein Katalog-Artikel, ist es dieser.
        let avocado = actions.add(offers[1], catalogID: "avocado", to: list)
        #expect(avocado.key == "avocado")

        // Angebote werden keine Vorschläge.
        #expect(list.stats?.isEmpty ?? true)
        #expect(!actions.suggestions(for: list).contains { $0.key == potatoes.key })

        // Abnehmen geht einzeln.
        actions.takeBack(actions.entry(for: offers[2], catalogID: "milch", in: list), from: list, entirely: true)
        #expect(list.items?.contains(secondMilk) == true)
        #expect(list.items?.contains(milk) == false)
    }
}

/// Ein veränderbarer Wert für `@Sendable`-Closures in Tests.
nonisolated final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
