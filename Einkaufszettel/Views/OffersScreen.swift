import ImageIO
import CoreData
import SwiftUI

/// Die Angebote der Woche, erreichbar über das Hauptmenü (iPhone: Listenmenü im Titel, Mac:
/// Seitenleiste). Oben wählt man den Markt, darunter stehen die Angebote nach den Rubriken des
/// Markts als Raster großer Kacheln; die Chips springen zur Rubrik. Ein Tipp auf eine Kachel setzt
/// den Artikel auf die gerade offene Liste, der nächste nimmt ihn wieder herunter.
struct OffersScreen: View {
    @ObservedObject var list: ShoppingList
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(OfferStore.self) private var store: OfferStore?
    @FetchRequest private var openItems: FetchedResults<ListItem>

    /// Pro Gerät gemerkt.
    @AppStorage("offersMarket") private var market = Market.aldi
    @State private var addCount = 0
    @State private var removeCount = 0
    /// Sucht in allen Märkten zugleich.
    @State private var query = ""
    #if os(macOS)
    @FocusState private var isSearchFocused: Bool
    #endif
    /// Rubriken, die seit dem Öffnen umgeklappt wurden; sonst gilt `Offer.startsCollapsed`.
    @State private var toggledSections: Set<String> = []

    private static let otherTitle = "Weitere Angebote"
    private static let topID = "oben"

    /// Symbol zu einer Rubrik des Markts, passend zu den Rubriken der Liste. Nur fürs Auge:
    /// die Angebote selbst ordnet das nicht dem Katalog zu.
    private func symbol(for title: String) -> String {
        if let market = Market.allCases.first(where: { $0.name == title }) {
            return switch market {
            case .aldi: "storefront"
            case .edeka: "storefront.fill"
            case .lidl: "storefront.circle"
            }
        }
        let text = Catalog.normalize(title)
        let table: [([String], String)] = [
            (["obst", "gemuse"], "carrot"),
            (["fleisch", "wurst", "fisch"], "fish"),
            (["molkerei", "kase", "gekuhlt", "kuhlregal"], "refrigerator"),
            (["tiefkuhl"], "snowflake"),
            (["alkoholisch"], "wineglass"),
            (["getrank"], "waterbottle"),
            (["snack", "suss", "knabber", "nasch"], "popcorn"),
            (["brot", "geback", "back"], "birthday.cake"),
            (["grundnahrung", "haltbar", "vorrat"], "cabinet"),
            (["fruhstuck", "kaffee"], "cup.and.saucer"),
            (["drogerie", "kosmetik", "bad"], "cross.case"),
            (["tier"], "pawprint"),
            (["pflanze", "garten", "vegan"], "leaf"),
            (["mode", "kleid"], "tshirt"),
            (["schlafzimmer"], "bed.double"),
            (["kuche"], "frying.pan"),
            (["haushalt", "wohnen"], "house"),
            (["gourmet"], "star"),
        ]
        return table.first { keys, _ in keys.contains { text.contains($0) } }?.1 ?? "tag"
    }

    init(list: ShoppingList) {
        self.list = list
        _openItems = FetchRequest(
            sortDescriptors: [SortDescriptor(\ListItem.name)],
            predicate: NSPredicate(format: "list == %@ AND isDone == NO", list)
        )
    }

    private var actions: ShoppingActions { ShoppingActions(context: context) }

    private var counts: [String: Int] {
        Dictionary(openItems.map { ($0.key, Int($0.quantity)) }, uniquingKeysWith: +)
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Die Rubriken des gewählten Markts in seiner Reihenfolge; beim Suchen die Treffer je Markt.
    private func sections(of store: OfferStore) -> [(title: String, offers: [Offer])] {
        if isSearching {
            return Market.allCases.compactMap { market in
                let hits = store.offers(in: market).filter { $0.matches(query) }
                return hits.isEmpty ? nil : (market.name, hits)
            }
        }
        let offers = store.offers(in: market)
        var titles: [String] = []
        var grouped: [String: [Offer]] = [:]
        for offer in offers {
            let title = offer.displaySection ?? Self.otherTitle
            if grouped[title] == nil { titles.append(title) }
            grouped[title, default: []].append(offer)
        }
        return titles.map { ($0, grouped[$0] ?? []) }
    }

    private func toggleKey(_ title: String) -> String { "\(market.rawValue):\(title)" }

    /// Beim Suchen ist nichts eingeklappt, sonst fehlten Treffer.
    private func isCollapsed(_ title: String) -> Bool {
        !isSearching && Offer.startsCollapsed(section: title) != toggledSections.contains(toggleKey(title))
    }

    /// Bewusst ohne Animation: das lazy Raster kennt die Lage der Kacheln außerhalb des Bildschirms nicht
    /// und ließe sie und die Titel mal von oben, mal von unten hereinfahren. Nur der Pfeil dreht sich.
    private func toggle(_ title: String) {
        toggledSections.formSymmetricDifference([toggleKey(title)])
    }

    var body: some View {
        NavigationStack {
            Group {
                if let store {
                    content(store)
                } else {
                    ContentUnavailableView("Keine Angebote", systemImage: "tag")
                }
            }
            .background(Theme.background)
            #if os(iOS)
            .navigationTitle("Angebote")
            .searchable(text: $query, prompt: "Angebote durchsuchen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            #endif
            .toolbar {
                #if os(iOS)
                // Titel und Zeitraum stehen zusammen links und sparen in der Leiste eine Zeile.
                ToolbarItem(placement: .topBarLeading) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Angebote")
                            .font(.title3.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        if !isSearching, let store, let period = OfferText.period(of: store.offers(in: market)) {
                            Text("gültig \(period)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 720, idealWidth: 820, minHeight: 600, idealHeight: 760)
        #endif
        .sensoryFeedback(.impact(weight: .light), trigger: addCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: removeCount)
    }

    private func content(_ store: OfferStore) -> some View {
        let sections = sections(of: store)
        let counts = counts
        let now = Date()
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    if sections.isEmpty {
                        if isSearching {
                            ContentUnavailableView.search(text: query)
                                .padding(.top, 60)
                        } else {
                            empty(store)
                        }
                    }
                    // Ein einziges Raster für alle Rubriken. Je Rubrik ein eigenes lazy Raster in einem lazy
                    // Stapel verschätzt sich bei den Höhen und wirft die Scrollposition zum Rubriktitel zurück.
                    // Ab 160 Punkt: zwei Kacheln nebeneinander auf dem iPhone, mehr auf iPad und Mac.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(sections, id: \.title) { section in
                            Section {
                                ForEach(isCollapsed(section.title) ? [] : section.offers) { offer in
                                    tile(offer, store: store, counts: counts, now: now)
                                }
                            } header: {
                                sectionHeader(section.title, count: section.offers.count,
                                              onList: section.offers.count { counts[$0.itemKey, default: 0] > 0 })
                                    .id(section.title)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Text(OfferText.status(of: store, now: now))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(20)
                }
                .padding(.bottom, 12)
            }
            .refreshable { await store.refresh() }
            // Leiste statt Einschub: darunter läuft der Inhalt weich unscharf aus.
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    #if os(macOS)
                    titleRow(store)
                    #endif
                    if !isSearching {
                        header(sections: sections) { title in
                            if isCollapsed(title) { toggle(title) }
                            // Erst im nächsten Durchlauf, damit nur das Scrollen animiert, nicht das Aufklappen.
                            Task { withAnimation(.snappy) { proxy.scrollTo(title, anchor: .top) } }
                        }
                    }
                }
            }
            .onChange(of: market) { proxy.scrollTo(Self.topID, anchor: .top) }
            .onChange(of: query) { proxy.scrollTo(Self.topID, anchor: .top) }
        }
    }

    /// Titel einer Rubrik; ein Tipp klappt sie auf oder zu. Das Abzeichen zählt die Angebote daraus, die auf
    /// der Liste stehen, damit man sie auch zugeklappt sieht.
    @ViewBuilder
    private func sectionHeader(_ title: String, count: Int, onList: Int) -> some View {
        let label = Label(title, systemImage: symbol(for: title))
            // Wie die Kategorien der Liste.
            .font(.headline)
            .foregroundStyle(.secondary)
        if isSearching {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
        } else {
            let collapsed = isCollapsed(title)
            Button {
                toggle(title)
            } label: {
                HStack(spacing: 8) {
                    label
                    if onList > 0 { CountBadge(count: onList) }
                    Spacer(minLength: 0)
                    if collapsed {
                        Text(count, format: .number)
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(collapsed ? -90 : 0))
                        .animation(.snappy(duration: 0.2), value: collapsed)
                }
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue("\(count) Angebote, \(onList > 0 ? "\(onList) auf der Liste, " : "")\(collapsed ? "eingeklappt" : "ausgeklappt")")
            .accessibilityAddTraits([.isHeader, .isButton])
        }
    }

    private var marketPicker: some View {
        Picker("Markt", selection: $market) {
            ForEach(Market.allCases) { market in
                Text(market.name).tag(market)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    #if os(macOS)
    /// Titel, Zeitraum, Markt und Suche in einer Zeile. Eigene Zeile statt Titelleiste: in einem Sheet setzt
    /// macOS Titel und Suchfeld versetzt untereinander.
    private func titleRow(_ store: OfferStore) -> some View {
        HStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Angebote")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if !isSearching, let period = OfferText.period(of: store.offers(in: market)) {
                    Text("gültig \(period)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .fixedSize()
            Spacer(minLength: 0)
            marketPicker
                .fixedSize()
                // Die Suche läuft über alle Märkte.
                .disabled(isSearching)
            searchField
                .frame(width: 220)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Angebote durchsuchen", text: $query)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
            if !query.isEmpty {
                Button("Suche löschen", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Theme.card, in: .capsule)
        .overlay {
            Capsule().strokeBorder(isSearchFocused ? Color.accentColor : Theme.hairline, lineWidth: isSearchFocused ? 2 : 1)
        }
        .contentShape(.capsule)
        .onTapGesture { isSearchFocused = true }
        .background {
            Button("Suchen") { isSearchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
    #endif

    /// Markt wählen (auf dem Mac steht er in der Titelzeile) und Sprung zu den Rubriken.
    private func header(sections: [(title: String, offers: [Offer])], jump: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(iOS)
            marketPicker
                .padding(.horizontal, 16)
            #endif
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(sections, id: \.title) { section in
                        Button {
                            jump(section.title)
                        } label: {
                            Label(section.title, systemImage: symbol(for: section.title))
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .background(Theme.card, in: .capsule)
                                .overlay { Capsule().strokeBorder(Theme.hairline) }
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    /// Das Produktfoto wird das Bild des Artikels, damit auf der Liste genau dieses Produkt steht.
    private func takePhoto(of offer: Offer, for item: ListItem) {
        guard item.catalogID == nil, item.photo == nil, let url = offer.imageURL else { return }
        Task {
            guard let image = await OfferImageCache.load(url) else { return }
            let png = offer.market.hasCutoutPhotos ? PhotoIcon.product(image) : await PhotoIcon.make(from: image)
            // Inzwischen kann der Artikel wieder herunter oder auf eine andere Liste verschoben sein.
            guard let png, item.managedObjectContext != nil, !item.isDeleted, item.photo == nil else { return }
            actions.setIcon(.photo(png), for: item)
        }
    }

    private func empty(_ store: OfferStore) -> some View {
        ContentUnavailableView {
            Label("Keine Angebote", systemImage: "tag")
        } description: {
            Text(store.isLoading
                 ? "Die Angebote werden geladen …"
                 : "Für \(market.name) gibt es gerade keine Angebote. Herunterziehen lädt neu.")
        }
        .padding(.top, 60)
    }

    private func tile(_ offer: Offer, store: OfferStore, counts: [String: Int], now: Date) -> some View {
        let entry = actions.entry(for: offer)
        let count = counts[entry.key] ?? 0
        return OfferTile(
            offer: offer,
            entry: entry,
            count: count,
            now: now,
            add: {
                let item = actions.add(offer, to: list)
                addCount += 1
                takePhoto(of: offer, for: item)
            },
            remove: {
                actions.takeBack(entry, from: list, entirely: true)
                removeCount += 1
            }
        )
    }
}

/// Ein Angebot als Kachel: großes Produktfoto, darunter Marke, Name, Packung und Preis. Ein Tipp setzt
/// den Artikel auf die Liste, ein Tipp auf die aktive Kachel nimmt ihn herunter; die Anzahl oben
/// rechts zählt eins hoch.
private struct OfferTile: View {
    let offer: Offer
    let entry: Entry
    let count: Int
    let now: Date
    let add: () -> Void
    let remove: () -> Void

    /// Platz für vier Zeilen, damit alle Kacheln gleich hoch sind: Marke und Name gehen vor, die Packung
    /// bekommt den Rest (eine oder zwei Zeilen).
    @ScaledMetric(relativeTo: .subheadline) private var textHeight = 78

    private var isOnList: Bool { count > 0 }

    var body: some View {
        Button(action: isOnList ? remove : add) {
            VStack(alignment: .leading, spacing: 6) {
                OfferImage(url: offer.imageURL, isCutout: offer.market.hasCutoutPhotos) {
                    ItemIcon(name: entry.name, catalogID: entry.catalogID, categoryID: entry.categoryID,
                             custom: entry.icon, size: 80)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 96)
                .overlay(alignment: .bottomLeading) {
                    if let discount = offer.discount {
                        Text(discount)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.offer, in: .capsule)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    if let brand {
                        Text(brand)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    Text(offer.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .layoutPriority(1)
                    if let detail = offer.detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            // Lieber etwas kleiner als ein abgeschnittener Grundpreis.
                            .minimumScaleFactor(0.85)
                    }
                }
                .frame(height: textHeight, alignment: .topLeading)
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(offer.formattedPrice)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.offer)
                    if let regular = offer.regularPrice {
                        Text(Offer.formatted(cents: regular))
                            .font(.caption)
                            .monospacedDigit()
                            .strikethrough()
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if let start = offer.startHint(at: now) {
                        Text(start)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.offer)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(isOnList ? Color.accentColor : Theme.hairline, lineWidth: isOnList ? 2 : 1)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(isOnList ? "\(count) auf der Liste" : "nicht auf der Liste")
        .accessibilityHint(isOnList ? "Nimmt den Artikel von der Liste" : "Setzt den Artikel auf die Liste")
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .topTrailing) {
            if isOnList {
                Button(action: add) {
                    CountBadge(count: count, size: .large)
                        .padding(8)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(entry.name) eins mehr")
            } else {
                CountBadge(count: 0, size: .large)
                    // Deckend: die Fotos von Lidl reichen mit farbigem Grund bis darunter.
                    .background(Theme.card, in: .circle)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .animation(.snappy(duration: 0.2), value: count)
    }

    /// Herkunft und Marke über dem Namen („Frankreich · EDEKA Herzstücke").
    private var brand: String? {
        let parts = [offer.origin, offer.displayBrand].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        var parts = [brand, offer.name, offer.detail, offer.formattedPrice, offer.discount].compactMap(\.self)
        if let start = offer.startHint(at: now) { parts.append(start) }
        return parts.joined(separator: ", ")
    }
}

/// Das Produktfoto des Markts. Bis es da ist, bleibt die Fläche ruhig leer und das Foto blendet kurz
/// ein; ein schon geladenes steht sofort da. Nur wenn es kein Foto gibt, zeigt die Kachel das Bild des
/// Artikels.
private struct OfferImage<Fallback: View>: View {
    let url: URL?
    /// Sonst bekommt das Foto runde Ecken, weil sein Hintergrund mit zu sehen ist.
    let isCutout: Bool
    @ViewBuilder let fallback: () -> Fallback

    @State private var image: CGImage?
    @State private var failed = false

    init(url: URL?, isCutout: Bool, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.url = url
        self.isCutout = isCutout
        self.fallback = fallback
        _image = State(initialValue: url.flatMap(OfferImageCache.cached))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: isCutout ? 0 : 8))
                    .transition(.opacity)
            } else if failed || url == nil {
                fallback()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
        .task(id: url) {
            guard image == nil, let url else { return }
            if let loaded = await OfferImageCache.load(url) {
                withAnimation(.easeOut(duration: 0.18)) { image = loaded }
            } else {
                failed = true
            }
        }
    }
}

/// Die Produktfotos der Angebote, verkleinert auf Kachelgröße. Im Speicher für die Sitzung, auf der
/// Platte über den eigenen URL-Cache, damit sie beim nächsten Öffnen nicht neu geladen werden.
enum OfferImageCache {
    /// Längste Kante in Pixeln: das Bild ist 96 Punkt hoch und breiter als hoch, bei dreifacher Auflösung reichen 420.
    nonisolated private static let maxPixelSize = 420
    private static let memory: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.countLimit = 600
        return cache
    }()
    nonisolated private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 150 << 20,
                                          directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
                                              .first?.appending(path: "Angebotsbilder"))
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: configuration)
    }()

    static func cached(_ url: URL) -> CGImage? {
        memory.object(forKey: url as NSURL)
    }

    static func load(_ url: URL) async -> CGImage? {
        if let hit = cached(url) { return hit }
        guard let image = await download(url) else { return nil }
        memory.setObject(image, forKey: url as NSURL)
        return image
    }

    @concurrent
    nonisolated private static func download(_ url: URL) async -> CGImage? {
        guard let (data, _) = try? await session.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Texte rund um die Angebote, die mehrere Ansichten brauchen.
enum OfferText {
    private static let locale = Locale(identifier: "de_DE")

    /// „21.12. – 26.12."
    static func period(of offers: [Offer]) -> String? {
        guard let from = offers.compactMap(\.validFrom).min(),
              let until = offers.compactMap(\.validUntil).max()
        else { return nil }
        let style = Date.FormatStyle.dateTime.day(.twoDigits).month(.twoDigits).locale(locale)
        return "\(from.formatted(style)) – \(until.formatted(style))"
    }

    /// Stand der Angebote und welcher Markt zuletzt nicht zu lesen war.
    static func status(of store: OfferStore, now: Date) -> String {
        var lines: [String] = []
        for market in Market.allCases where store.failedMarkets.contains(market) {
            lines.append("\(market.name) war nicht zu erreichen oder hat die Seite umgebaut.")
        }
        if let updatedAt = store.updatedAt {
            let time = updatedAt.formatted(.dateTime.hour().minute().locale(locale))
            let day = Calendar.current.isDate(updatedAt, inSameDayAs: now)
                ? "heute"
                : updatedAt.formatted(.dateTime.weekday(.wide).day().month().locale(locale))
            lines.append("Stand: \(day), \(time) Uhr. Herunterziehen lädt neu.")
        }
        return lines.joined(separator: "\n")
    }
}

/// Ein Markt als Mini-Abzeichen in seinen Farben.
struct MarketBadge: View {
    let market: Market

    var body: some View {
        Text(market.shortName)
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.3)
            .foregroundStyle(foreground)
            .padding(.horizontal, 4)
            .frame(height: 15)
            .background(background, in: .rect(cornerRadius: 3))
            .accessibilityLabel("Angebot bei \(market.shortName)")
    }

    private var foreground: Color {
        switch market {
        case .aldi: .white
        case .edeka: Color(red: 0.11, green: 0.23, blue: 0.55)
        case .lidl: Color(red: 1.0, green: 0.94, blue: 0.0)
        }
    }

    private var background: Color {
        switch market {
        case .aldi: Color(red: 0.0, green: 0.12, blue: 0.37)
        case .edeka: Color(red: 1.0, green: 0.84, blue: 0.0)
        case .lidl: Color(red: 0.0, green: 0.31, blue: 0.67)
        }
    }
}
