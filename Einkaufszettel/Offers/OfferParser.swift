import Foundation

/// Liest die Angebote aus den öffentlichen Angebotsseiten der Märkte.
///
/// - ALDI Nord baut die Seite mit Next.js; die Angebote stehen samt Zeitraum und Rubrik als JSON in
///   `__NEXT_DATA__`. Rubriken ohne Lebensmittel (Mode, Bad, Küche …) fallen weg.
/// - EDEKA Bossat zeigt eine Auswahl aus dem Prospekt als HTML-Kacheln. Der ganze Prospekt ist ein
///   PDF aus Bildern und bleibt außen vor.
nonisolated enum OfferParser {
    enum Failure: Error, Equatable {
        /// Die Seite sieht anders aus als erwartet.
        case unexpectedPage(String)
    }

    static func offers(for market: Market, html: String, now: Date = Date(), calendar: Calendar = .current) throws -> [Offer] {
        switch market {
        case .aldi: try aldi(html: html, calendar: calendar)
        case .edeka: try edeka(html: html, now: now, calendar: calendar)
        }
    }

    // MARK: ALDI Nord

    private struct NextData: Decodable {
        struct Props: Decodable { let pageProps: PageProps }
        struct PageProps: Decodable { let apiData: String }
        let props: Props
    }

    /// Ein Eintrag in `apiData`: `["OFFER_GET", {"req": …, "res": …}]`.
    private struct APIEntry: Decodable {
        let name: String
        let response: Response?

        init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            name = try container.decode(String.self)
            response = try? container.decode(Wrapper.self).res
        }

        private struct Wrapper: Decodable { let res: Response }
    }

    /// Ein Eintrag, der fehlen oder anders aussehen darf: dann fällt nur er weg, nicht die ganze Seite.
    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    private struct Response: Decodable {
        let algoliaDataMap: [String: Lenient<Product>]
        let categories: [Block]
    }

    /// Ein Zeitraum („Aktion Mo. 21.12.") mit seinen Rubriken.
    private struct Block: Decodable {
        let startDate: String?
        let endDate: String?
        let content: [Lenient<Section>]
    }

    private struct Section: Decodable {
        let title: String?
        /// Fehlt bei leeren Rubriken, die ALDI manchmal stehen lässt.
        let productIds: [String]?
    }

    private struct Product: Decodable {
        let objectID: String
        let name: String
        let brandName: String?
        let salesUnit: String?
        let currentPrice: Price?
        let assets: [Asset]?
    }

    private struct Price: Decodable {
        struct Strike: Decodable { let strikePriceValue: Double }
        struct Base: Decodable {
            let basePriceValue: Double
            let basePriceScale: String?
        }
        struct Labels: Decodable { let promoText1: String? }

        let priceValue: Double
        let strikePrice: Strike?
        let basePrice: [Base]?
        let priceTagLabels: Labels?
    }

    private struct Asset: Decodable { let url: String }

    static func aldi(html: String, calendar: Calendar = .current) throws -> [Offer] {
        guard let json = between(html, #"<script id="__NEXT_DATA__""#, "</script>")
            .flatMap({ between($0, ">", nil) })
        else { throw Failure.unexpectedPage("ALDI: __NEXT_DATA__ fehlt") }
        let decoder = JSONDecoder()
        let next = try decoder.decode(NextData.self, from: Data(json.utf8))
        let entries = try decoder.decode([APIEntry].self, from: Data(next.props.pageProps.apiData.utf8))
        guard let response = entries.first(where: { $0.name == "OFFER_GET" })?.response
        else { throw Failure.unexpectedPage("ALDI: keine Angebote in den Daten") }

        var offers: [Offer] = []
        var seen: Set<String> = []
        for block in response.categories {
            let content = block.content.compactMap(\.value).map { section in
                (title: section.title, products: (section.productIds ?? []).compactMap { response.algoliaDataMap[$0]?.value })
            }
            let products = content.flatMap(\.products)
            // Lebensmittel und Drogerie tragen fast immer einen Grundpreis, Handtücher und Töpfe nie.
            let withBasePrice = products.count(where: { !($0.currentPrice?.basePrice ?? []).isEmpty })
            guard !products.isEmpty, withBasePrice * 2 >= products.count else { continue }
            let from = block.startDate.flatMap { day($0, calendar: calendar) }
            let until = block.endDate.flatMap { day($0, calendar: calendar) }.flatMap { endOfDay($0, calendar: calendar) }
            let sections = content.flatMap { section in
                section.products.map { (product: $0, category: categoryName(section.title)) }
            }
            for (product, category) in sections {
                guard let price = product.currentPrice, seen.insert(product.objectID).inserted else { continue }
                let base = price.basePrice?.first.map { base in
                    "1 \(base.basePriceScale ?? "kg") = \(Offer.formatted(cents: cents(base.basePriceValue)))"
                }
                let detail = [product.salesUnit, base].compactMap { $0?.trimmed.nilIfEmpty }.joined(separator: " · ")
                offers.append(Offer(
                    id: "aldi:\(product.objectID)",
                    market: .aldi,
                    name: product.name.trimmed,
                    brand: product.brandName?.trimmed.nilIfEmpty,
                    detail: detail.nilIfEmpty,
                    price: cents(price.priceValue),
                    regularPrice: price.strikePrice.map { cents($0.strikePriceValue) },
                    discount: price.priceTagLabels?.promoText1?.trimmed.nilIfEmpty,
                    imageURL: product.assets?.first.flatMap { URL(string: $0.url + "?bfc=on&wid=480&fmt=png-alpha") },
                    validFrom: from,
                    validUntil: until,
                    category: category
                ))
            }
        }
        guard !offers.isEmpty else { throw Failure.unexpectedPage("ALDI: keine Angebote gefunden") }
        return offers
    }

    /// „Frische-Aktion: Obst & Gemüse" → „Obst & Gemüse"; Mo- und Mi-Aktion landen so in einer Rubrik.
    static func categoryName(_ title: String?) -> String? {
        guard var title = title?.trimmed.nilIfEmpty else { return nil }
        if let colon = title.firstIndex(of: ":") {
            let rest = String(title[title.index(after: colon)...]).trimmed
            if !rest.isEmpty { title = rest }
        }
        return title
    }

    // MARK: EDEKA Bossat

    static func edeka(html: String, now: Date = Date(), calendar: Calendar = .current) throws -> [Offer] {
        let validity = edekaValidity(in: html, now: now, calendar: calendar)
        var offers: [Offer] = []
        for article in html.components(separatedBy: #"<article class="component-products-regular-entry">"#).dropFirst() {
            let article = article.components(separatedBy: "</article>").first ?? article
            guard let title = text(of: "component-products-entry-title", in: article),
                  let euros = between(article, #"<span class="euros">"#, "</span>").map(digits),
                  let cents = between(article, #"<span class="cents">"#, "</span>").map(digits),
                  let price = Int(euros + cents.padding(toLength: 2, withPad: "0", startingAt: 0))
            else { continue }
            let image = between(article, #"<img src=""#, "\"").flatMap { URL(string: decodeEntities($0)) }
            offers.append(Offer(
                id: "edeka:" + (image?.lastPathComponent ?? Catalog.normalize(title)),
                market: .edeka,
                name: title,
                brand: nil,
                detail: text(of: "component-products-entry-description", in: article),
                price: price,
                regularPrice: nil,
                discount: nil,
                imageURL: image,
                validFrom: validity?.from,
                validUntil: validity?.until
            ))
        }
        guard !offers.isEmpty else { throw Failure.unexpectedPage("EDEKA: keine Angebote gefunden") }
        return offers
    }

    /// „Die Angebote der Woche sind gültig vom 21.12. bis zum 26.12.2026."
    static func edekaValidity(in html: String, now: Date, calendar: Calendar) -> (from: Date, until: Date)? {
        let pattern = /gültig vom\s+(\d{1,2})\.(\d{1,2})\.(\d{4})?\s+bis zum\s+(\d{1,2})\.(\d{1,2})\.(\d{4})/
        guard let match = html.firstMatch(of: pattern),
              let endYear = Int(match.6), let endMonth = Int(match.5), let endDay = Int(match.4),
              let startMonth = Int(match.2), let startDay = Int(match.1)
        else { return nil }
        // Ohne Jahr am Anfang: dasselbe wie am Ende, außer die Woche reicht über Silvester.
        let startYear = match.3.flatMap { Int($0) } ?? (startMonth > endMonth ? endYear - 1 : endYear)
        guard let from = calendar.date(from: DateComponents(year: startYear, month: startMonth, day: startDay)),
              let last = calendar.date(from: DateComponents(year: endYear, month: endMonth, day: endDay)),
              let until = endOfDay(last, calendar: calendar)
        else { return nil }
        return (from, until)
    }

    // MARK: Hilfen

    private static func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

    private static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func endOfDay(_ day: Date, calendar: Calendar) -> Date? {
        calendar.date(byAdding: DateComponents(day: 1, second: -1), to: calendar.startOfDay(for: day))
    }

    private static func digits(_ text: String) -> String { text.filter(\.isNumber) }

    /// Der Text zwischen `start` und `end` (ohne `end`: bis zum Schluss).
    private static func between(_ text: String, _ start: String, _ end: String?) -> String? {
        guard let lower = text.range(of: start) else { return nil }
        let rest = text[lower.upperBound...]
        guard let end else { return String(rest) }
        guard let upper = rest.range(of: end) else { return nil }
        return String(rest[..<upper.lowerBound])
    }

    /// Der Text des Elements mit dieser Klasse, ohne Tags und Entities, Leerraum zusammengezogen.
    private static func text(of className: String, in html: String) -> String? {
        guard let inner = between(html, #"class="\#(className)""#, "</p>").flatMap({ between($0, ">", nil) })
        else { return nil }
        let plain = decodeEntities(inner.replacing(/<[^>]+>/, with: " "))
        return plain.split(whereSeparator: \.isWhitespace).joined(separator: " ").nilIfEmpty
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["&amp;": "&", "&quot;": "\"", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        var result = text.replacing(/&#(x?)([0-9a-fA-F]+);/) { match in
            let value = UInt32(match.2, radix: match.1.isEmpty ? 10 : 16)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.0)
        }
        for (entity, character) in named { result = result.replacingOccurrences(of: entity, with: character) }
        return result
    }
}

nonisolated private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
