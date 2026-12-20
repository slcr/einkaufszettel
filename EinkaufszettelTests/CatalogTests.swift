import Foundation
import Testing
@testable import Einkaufszettel
#if canImport(UIKit)
import UIKit
#endif

struct CatalogTests {
    let catalog = Catalog.bundled

    @Test func `bundled catalog is complete and consistent`() {
        #expect(catalog.items.count == 157)
        #expect(Set(catalog.items.map(\.id)).count == catalog.items.count)
        let categoryIDs = Set(catalog.categories.map(\.id))
        #expect(catalog.items.allSatisfy { categoryIDs.contains($0.category) })
        #expect(catalog.categories.first?.id == "obst-gemuese")
        #expect(catalog.categories.last?.id == Catalog.fallbackCategoryID)
    }

    @Test(arguments: [
        ("Milch", "milch"), ("milch", "milch"), ("Klopapier", "toilettenpapier"), ("Karotten", "moehren"),
        ("MÖHREN", "moehren"), ("mohren", "moehren"), ("Süsskartoffel", "suesskartoffel"),
        ("  Rote   Bete ", "rote-beete"), ("Müllsäcke 60 l", "muellsaecke"), ("Schokocreme", "nutella"),
    ])
    func `names and aliases match`(text: String, id: String) {
        #expect(catalog.match(text)?.id == id)
    }

    @Test func `unknown text does not match`() {
        #expect(catalog.match("Hefeflocken") == nil)
        #expect(catalog.match("") == nil)
    }

    @Test func `an item name beats another item's alias`() {
        // „Tomaten" ist Artikel, „Gehackte Tomaten" nur Alias der passierten Tomaten.
        #expect(catalog.match("Tomaten")?.id == "tomaten")
        #expect(catalog.match("Gehackte Tomaten")?.id == "passierte-tomaten")
    }

    @Test func `unknown category falls back`() {
        #expect(catalog.category(id: "gibt-es-nicht").id == Catalog.fallbackCategoryID)
        #expect(catalog.order(ofCategory: "obst-gemuese") < catalog.order(ofCategory: "drogerie"))
    }

    @Test func `match quality prefers prefixes`() {
        #expect(Catalog.matchQuality(term: "milch", query: "mil") == 0)
        #expect(Catalog.matchQuality(term: "griechischer joghurt", query: "jog") == 1)
        #expect(Catalog.matchQuality(term: "buttermilch", query: "milch") == 2)
        #expect(Catalog.matchQuality(term: "brot", query: "milch") == nil)
    }

    #if canImport(UIKit)
    @Test func `category symbols exist`() {
        for category in catalog.categories {
            #expect(UIImage(systemName: category.symbol) != nil, "SF Symbol fehlt: \(category.symbol)")
        }
    }
    #endif
}

struct FrequencyTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func `score halves every half life`() {
        let later = start.addingTimeInterval(Frequency.halfLife)
        #expect(abs(Frequency.decayed(4, since: start, now: later) - 2) < 1e-9)
        #expect(Frequency.decayed(4, since: start, now: start) == 4)
        #expect(Frequency.decayed(4, since: nil, now: start) == 4)
    }

    @Test func `bump adds one to the decayed score`() {
        let later = start.addingTimeInterval(Frequency.halfLife)
        #expect(abs(Frequency.bumped(4, since: start, now: later) - 3) < 1e-9)
        #expect(Frequency.bumped(0, since: nil, now: start) == 1)
    }
}

struct QuantityParserTests {
    @Test(arguments: [
        ("Milch", nil, "Milch"), ("3 Milch", 3, "Milch"), ("3x Milch", 3, "Milch"), ("3× Milch", 3, "Milch"),
        ("Milch 3", 3, "Milch"), ("drei Milch", 3, "Milch"), ("Drei Milch", 3, "Milch"), ("ein Brot", 1, "Brot"),
        ("10 Eier", 10, "Eier"), ("5 herzhafte Babygläschen", 5, "herzhafte Babygläschen"),
        ("Eis", nil, "Eis"), ("Rote Beete", nil, "Rote Beete"), ("Müllsäcke 60 l", nil, "Müllsäcke 60 l"),
        ("0 Milch", nil, "0 Milch"), ("100 Milch", nil, "100 Milch"), ("", nil, ""), ("  2   Gurken ", 2, "Gurken"),
    ] as [(String, Int?, String)])
    func `quantity is split from the name`(text: String, quantity: Int?, name: String) {
        #expect(QuantityParser.parse(text) == QuantityParser.Result(quantity: quantity, name: name))
    }
}

struct TileTextTests {
    @Test func `breaks at spaces first, then at marked joints, latest first`() {
        #expect(TileText.candidates(markup: "Milch") == ["Milch"])
        #expect(TileText.candidates(markup: "Spül|maschinen|tabs")
            == ["Spülmaschinentabs", "Spülmaschinen-\ntabs", "Spül-\nmaschinentabs"])
        #expect(TileText.candidates(markup: "Körniger Frisch|käse")
            == ["Körniger Frischkäse", "Körniger\nFrischkäse", "Körniger Frisch-\nkäse"])
    }

    @Test func `no second hyphen after an existing separator`() {
        #expect(TileText.candidates(markup: "Ovomaltine-|Aufstrich") == ["Ovomaltine-Aufstrich", "Ovomaltine-\nAufstrich"])
        #expect(TileText.candidates(markup: "Mandel-/|Cashew|mus").contains("Mandel-/\nCashewmus"))
    }

    @Test func `most compact spelling is the fallback`() {
        #expect(TileText.mostCompact(markup: "Feuchtes Toiletten|papier") == "Feuchtes\nToilettenpapier")
        #expect(TileText.mostCompact(markup: "Spül|maschinen|tabs") == "Spül-\nmaschinentabs")
    }

    @Test func `catalog markup only adds joints to the name`() {
        for item in Catalog.bundled.items {
            #expect(TileText.plain(item.tileMarkup) == item.name)
        }
    }
}
