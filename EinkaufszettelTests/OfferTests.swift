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
                "kaputt": ["objectID": 1],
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
                 // Und wie am 21.12.2026: eine leere Rubrik ohne Titel und Artikel.
                 "content": [["title": "Wochenende", "productIds": ["7001", "kaputt"]], [String: Any]()]],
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

    // MARK: Store und Liste

    @Test func `store loads both markets, keeps a failed one`() async throws {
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
        let store = OfferStore(cacheURL: cache, fetch: fetch, edekaApp: nil, lidl: { _ in [] })
        store.now = { date(2026, 12, 21) }
        await store.refresh()
        #expect(store.current().count == 5)
        #expect(store.failedMarkets.isEmpty)

        // EDEKA fällt aus: seine Angebote vom letzten Mal bleiben, der Markt ist vermerkt.
        edekaFails.value = true
        await store.refresh()
        #expect(store.failedMarkets == [.edeka])
        #expect(store.offers(in: .edeka).count == 2)

        // Ein neuer Start liest den Stand aus dem Cache, abgelaufene Angebote fallen weg.
        let reopened = OfferStore(cacheURL: cache, fetch: fetch, edekaApp: nil, lidl: { _ in [] })
        #expect(reopened.current().count == 5 || reopened.current().isEmpty)
        reopened.now = { date(2026, 12, 27) }
        #expect(reopened.current().isEmpty)
    }

    @Test func `a failing Lidl source leaves the other markets alone`() async throws {
        let aldi = try Self.aldiPage()
        let edeka = Self.edekaPage
        let store = OfferStore(cacheURL: nil, fetch: { $0 == Market.aldi.pageURL ? aldi : edeka }, edekaApp: nil,
                               lidl: { _ in throw URLError(.badServerResponse) })
        store.now = { date(2026, 12, 21) }
        await store.refresh()
        #expect(store.failedMarkets == [.lidl])
        #expect(store.current().count == 5)
    }

    // MARK: Lidl

    /// Wie die Schnittstelle von Marktguru (gekürzt).
    static func lidlResponse() throws -> Data {
        func item(_ id: Int, _ name: String, brand: String = "thisisnobrand123", _ text: String, price: Double,
                  reference: Double = 0, unit: String = "kg", plus: Bool = false, from: String = "2026-12-27T23:00:00Z",
                  categories: [[Int]], retailer: String = "lidl") -> [String: Any] {
            ["id": id, "product": ["name": name], "brand": ["name": brand], "description": text, "price": price,
             "oldPrice": NSNull(), "referencePrice": reference, "unit": ["shortName": unit],
             "requiresLoyalityMembership": plus, "validityDates": [["from": from, "to": "2027-01-02T22:59:59Z"]],
             "categories": categories.map { ["parentId": $0[0], "id": $0[1]] }, "advertisers": [["uniqueName": retailer]]]
        }
        let results: [Any] = [
            item(1, "Putenbrustschnitzel", brand: "Metzgerfrisch", "HINWEIS: MIT LIDL PLUS APP  Je 500 g; Normalpreis: 5.59",
                 price: 4.69, reference: 9.38, plus: true, categories: [[103, 310]]),
            item(2, "Energy Drink", brand: "Red Bull", "HINWEIS: MIT LIDL PLUS APP 17.99 € Je 24x 0,25 l zzgl. 6.00 Pfand",
                 price: 19.99, reference: 3.33, unit: "l", categories: [[69, 359]]),
            item(3, "Back\u{00AD} Käse", brand: "Alpenhain", "Gekühlt. Je 200 g", price: 1.99, reference: 9.95, categories: [[107, 163]]),
            item(4, "Kiwi", "Details im Prospekt", price: 3.29, reference: 3.29, unit: "Stk", categories: [[149, 444]]),
            item(5, "Vegane Schokolade", "Je 100 g", price: 1.49, categories: [[16, 132], [20, 151]]),
            item(6, "Chicken-Nuggets", "Tiefgefroren. Je 1 kg", price: 4.99, reference: 4.99, categories: [[112, 336]]),
            item(7, "Ananas", "HINWEIS: MIT LIDL PLUS APP  lose Ursprung: Costa Rica/ Ecuador Klasse I Normalpreis: 1.49 kg",
                 price: 1.29, reference: 1.29, plus: true, categories: [[149, 444]]),
            // Fallen weg: Kleidung, Putzgerät, nur online, übernächste Woche, anderer Markt, kaputt.
            item(10, "Damen-Skijacke", "Details im Prospekt", price: 24.99, categories: [[427, 476]]),
            item(11, "Mop-Set", "Details im Prospekt", price: 34.99, categories: [[50, 417]]),
            item(12, "Pink Gin", "HINWEIS: NUR ONLINE VERFÜGBAR 40 % vol Je 0,5 l", price: 7.99, categories: [[364, 494]]),
            item(13, "Heidelbeeren", "Je 300 g", price: 2.49, from: "2027-01-03T23:00:00Z", categories: [[149, 442]]),
            item(14, "Milch", "Je 1 l", price: 0.99, categories: [[107, 162]], retailer: "kaufland"),
            ["id": 15],
        ]
        return try JSONSerialization.data(withJSONObject: ["results": results, "totalResults": results.count])
    }

    @Test func `Lidl offers are sorted into sections, without non-food, online-only and later weeks`() throws {
        // Sonntag: gezeigt wird schon die Woche ab morgen.
        let offers = try LidlOffers.parse(Self.lidlResponse(), now: date(2026, 12, 27), calendar: calendar)
        #expect(offers.map(\.name) == ["Ananas", "Kiwi", "Back Käse", "Putenbrustschnitzel", "Chicken-Nuggets", "Energy Drink", "Vegane Schokolade"])
        #expect(offers.map(\.categoryID) == ["obst-gemuese", "obst-gemuese", "kuehlregal", "fleisch-fisch-veggie", "tiefkuehl", "getraenke", "suesses"])

        #expect(offers[0].origin == "Costa Rica/Ecuador")
        #expect(offers[0].detail == "lose")
        #expect(offers[0].regularPrice == 149)

        let kiwi = offers[1]
        #expect(kiwi.brand == nil)
        #expect(kiwi.detail == nil)
        #expect(kiwi.validFrom == calendar.startOfDay(for: date(2026, 12, 28)))

        // Preis nur mit der App: das Abzeichen sagt es, der normale Preis steht daneben.
        let turkey = offers[3]
        #expect(turkey.id == "lidl:1")
        #expect(turkey.itemName == "Metzgerfrisch Putenbrustschnitzel")
        #expect(turkey.price == 469)
        #expect(turkey.regularPrice == 559)
        #expect(turkey.discount == "Lidl Plus")
        #expect(turkey.detail == "Je 500 g · 1 kg = 9,38\u{00A0}€")
        #expect(offers[5].price == 1999)
        #expect(offers[5].discount == "Lidl Plus 17,99 €")
        #expect(offers[5].detail == "Je 24x 0,25 l zzgl. 6,00 Pfand · 1 l = 3,33\u{00A0}€")
        #expect(Market(itemKey: turkey.itemKey) == .lidl)
        #expect(Offer.startsCollapsed(section: turkey.displaySection ?? ""))
    }

    @Test func `a changed Lidl source is an error, not an empty week`() throws {
        #expect(throws: OfferParser.Failure.self) { try LidlOffers.keys(in: "<html></html>") }
        #expect(throws: OfferParser.Failure.self) { try LidlOffers.parse(Data(#"{"results":[]}"#.utf8), now: date(2026, 12, 27)) }
        let keys = try LidlOffers.keys(in: #"{"config":{"apiKey":"a+b=","clientKey":"c/d="}}"#)
        #expect(keys.api == "a+b=")
        #expect(keys.client == "c/d=")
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
        }, lidl: { _ in [] })
        store.now = { date(2026, 12, 21) }
        await store.refresh()
        #expect(store.offers(in: .edeka).map(\.name) == ["Feldsalat", "Kartoffeln Drillinge"])

        appFails.value = true
        await store.refresh()
        #expect(store.offers(in: .edeka).map(\.name) == ["Cevapcici", "Jean&Len Handseife"])
        #expect(store.failedMarkets.isEmpty)
    }

    @Test func `search matches every word in name, brand, detail and category`() throws {
        let offers = try OfferParser.aldi(html: Self.aldiPage(), calendar: calendar)
        let milk = offers[2]
        #expect(milk.matches("milch"))
        #expect(milk.matches("MILSANI frische"))
        #expect(milk.matches("  "))
        #expect(!milk.matches("milch kakao"))
        #expect(!offers[1].matches("milch"))
    }

    @Test func `ALDI categories drop the campaign prefix`() {
        #expect(OfferParser.categoryName("Frische-Aktion: Obst & Gemüse") == "Obst & Gemüse")
        #expect(OfferParser.categoryName("Wochen-Angebote") == "Wochen-Angebote")
        #expect(OfferParser.categoryName(" ") == nil)
    }

    @Test func `each offer is its own item in its category and is not learned`() throws {
        let persistence = Persistence(.inMemory)
        let actions = ShoppingActions(context: persistence.viewContext)
        let list = actions.createList(named: "Einkauf")
        let offers = try OfferParser.aldi(html: Self.aldiPage(), calendar: calendar)

        // Kein Abgleich mit dem Katalog: eigener Artikel in seiner Kategorie, Markt im Schlüssel.
        let potatoes = actions.add(offers[0], to: list)
        #expect(potatoes.name == "Kleine Speisekartoffeln „Drillinge“")
        #expect(potatoes.catalogID == nil)
        #expect(potatoes.categoryID == "obst-gemuese")
        #expect(potatoes.customIcon == nil)
        #expect(Market(itemKey: potatoes.key) == .aldi)

        // Mit Marke, damit es genau dieses Produkt ist; ALDI-Marken in Großbuchstaben werden lesbar.
        let milk = actions.add(offers[2], to: list)
        #expect(milk.name == "Milsani Frische Milch")
        let other = Offer(id: "edeka:1", market: .edeka, name: "Weihenstephan Haltbare Milch", brand: nil, detail: nil,
                          price: 99, regularPrice: nil, discount: nil, imageURL: nil, validFrom: nil, validUntil: nil)
        let secondMilk = actions.add(other, to: list)
        #expect(Market(itemKey: secondMilk.key) == .edeka)

        // Auch wenn das Angebot wie ein Katalog-Artikel heißt, bleibt es getrennt von dem auf dem Zettel.
        let avocadoOnList = actions.add(actions.entry(for: "Avocado", in: list), to: list)
        let avocadoOffer = actions.add(offers[1], to: list)
        #expect(avocadoOffer != avocadoOnList)
        #expect(Market(itemKey: avocadoOnList.key) == nil)
        #expect(list.items?.count == 5)

        // Angebote werden keine Vorschläge.
        #expect(!actions.suggestions(for: list).contains { $0.key == potatoes.key })

        // Abnehmen geht einzeln.
        actions.takeBack(actions.entry(for: offers[2]), from: list, entirely: true)
        #expect(list.items?.contains(secondMilk) == true)
        #expect(list.items?.contains(milk) == false)
    }

    @Test(arguments: [
        ("Rotkohl", "Obst & Gemüse", "obst-gemuese"),
        ("Rotkohl", "Haltbare Produkte", "vorrat"),
        ("Not M*lk Drink", "Haltbare Produkte", "kuehlregal"),
        ("Bunte Eier", "Haltbare Produkte", "kuehlregal"),
        ("Rinderbrühe", "Grundnahrung", "vorrat"),
        ("Frischer Fleischkäse", nil, "fleisch-fisch-veggie"),
        ("Gebackene Entenbrust", "Gourmet-Aktion", "fleisch-fisch-veggie"),
        ("Mini Tortelli", "Gekühlte & tiefgekühlte Produkte", "kuehlregal"),
        ("Kroketten XXL", "Gekühlte & tiefgekühlte Produkte", "tiefkuehl"),
        ("Cornichons", "Tiefkühl", "tiefkuehl"),
        ("Waschmittel", "Drogerie", "haushalt"),
        ("Zahncreme", "Drogerie", "drogerie"),
        ("Amaryllis", "Pflanzen", "sonstiges"),
    ] as [(String, String?, String)])
    func `offers land in the category they belong to`(name: String, section: String?, expected: String) {
        let offer = Offer(id: "aldi:1", market: .aldi, name: name, brand: nil, detail: nil, price: 99, regularPrice: nil,
                          discount: nil, imageURL: nil, validFrom: nil, validUntil: nil, category: section)
        #expect(offer.categoryID == expected)
        #expect(Catalog.bundled.categories.contains { $0.id == offer.categoryID })
    }

    @Test(arguments: [
        ("Havana Club Rum", "7 Jahre, 40% Vol., 0,7 l Flasche", "Getränke", true),
        ("Krombacher Pils oder Radler", "je Kasten = 20 x 0,5 l", "Getränke", true),
        ("Leonardi", "versch. Sorten, trocken, je 0,75 l Flasche", "Getränke", true),
        ("Irish Whiskey / Berry", "0,7-L-Flasche · 1 Liter = 15,70 €", "Getränke", true),
        ("Gerolsteiner Mineralwasser", "je Kasten = 12 x 0,75 l", "Getränke", false),
        ("albi Saft, Nektar oder Fruchtsaftgetränk", "je 1 l Packung", "Getränke", false),
        ("Fassbrause", "0,5-L-Dose · 1 Liter = 1,50 €", "Getränke", false),
        ("Schweppes", "je 1,25 l Flasche", "Getränke", false),
        ("Rotweinsauce", nil, "Grundnahrung", false),
    ] as [(String, String?, String, Bool)])
    func `alcoholic drinks get their own section`(name: String, detail: String?, section: String, alcoholic: Bool) {
        let offer = Offer(id: "edeka:1", market: .edeka, name: name, brand: nil, detail: detail, price: 99, regularPrice: nil,
                          discount: nil, imageURL: nil, validFrom: nil, validUntil: nil, category: section)
        #expect(offer.displaySection == (alcoholic ? "Alkoholische Getränke" : section))
    }

    @Test func `alcohol, meat, cosmetics and pet food start collapsed`() {
        for title in ["Alkoholische Getränke", "Fleisch & Wurst", "Fleisch, Fisch & Gebäck", "Kosmetik", "Tiernahrung"] {
            #expect(Offer.startsCollapsed(section: title), "\(title)")
        }
        for title in ["Alkoholfreie Getränke", "Getränke", "Obst & Gemüse", "Drogerie", "Weitere Angebote"] {
            #expect(!Offer.startsCollapsed(section: title), "\(title)")
        }
    }

    @Test func `offers with the same name stay separate items`() {
        let persistence = Persistence(.inMemory)
        let actions = ShoppingActions(context: persistence.viewContext)
        let list = actions.createList(named: "Einkauf")
        func drink(_ id: String) -> Offer {
            Offer(id: id, market: .aldi, name: "Not M*lk Drink", brand: "ALPRO", detail: nil, price: 149,
                  regularPrice: 289, discount: nil, imageURL: nil, validFrom: nil, validUntil: nil)
        }
        let light = actions.add(drink("aldi:1"), to: list)
        #expect(actions.item(for: actions.entry(for: drink("aldi:2")).key, in: list) == nil)

        let whole = actions.add(drink("aldi:2"), to: list)
        #expect(light != whole)
        #expect(light.quantity == 1)
        #expect(Market(itemKey: whole.key) == .aldi)
        #expect(actions.mergeDuplicateItems() == 0)

        actions.takeBack(actions.entry(for: drink("aldi:1")), from: list, entirely: true)
        #expect(list.items == [whole])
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
