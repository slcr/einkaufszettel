import CoreData
import SwiftUI

/// Hinzufügen: die Artikel nach Häufigkeit dieser Liste, als Liste oder als Raster. Ein Tap setzt
/// den Artikel auf die Liste, der nächste nimmt ihn wieder herunter; die Anzahl ändern Plus und
/// Minus. Beim Tippen wird daraus eine Trefferliste; „3 Milch" setzt die Anzahl, Unbekanntes wird
/// ein Freitext-Artikel.
struct AddSheet: View {
    @ObservedObject var list: ShoppingList
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @FetchRequest private var openItems: FetchedResults<ListItem>

    @State private var query = ""
    @State private var filter = Filter.frequent
    /// Beim Öffnen einmal berechnet, damit die Kacheln nicht bei jedem Tap umsortieren.
    @State private var suggestions: [Entry] = []
    @State private var recent: [Entry] = []
    @State private var addCount = 0
    @State private var removeCount = 0
    /// Liegt Inhalt unter der Kopfzeile? Erst dann zeichnet sie ihren weichen Rand.
    @State private var isScrolled = false
    @FocusState private var isSearching: Bool
    /// Die Markierung im Suchfeld, siehe `selectQuery`.
    @State private var selection: TextSelection?
    @AppStorage("addLayout") private var layout = Layout.list

    private let catalog = Catalog.bundled

    /// Wie die Vorschläge gezeigt werden, umschaltbar über das Menü in der Titelleiste.
    private enum Layout: String, CaseIterable, Identifiable {
        case list
        case grid

        var id: Self { self }

        var title: String {
            switch self {
            case .list: "Liste"
            case .grid: "Raster"
            }
        }

        var symbol: String {
            switch self {
            case .list: "list.bullet"
            case .grid: "square.grid.2x2"
            }
        }
    }

    private enum Filter: Hashable {
        case frequent
        case recent
        case category(String)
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

    /// Eingabe ohne Anzahl. Ein Katalog-Name mit Zahl („Müllsäcke 60 l") bleibt ganz.
    private var parsed: QuantityParser.Result {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if catalog.match(trimmed) != nil { return .init(quantity: nil, name: trimmed) }
        return QuantityParser.parse(trimmed)
    }

    private var visibleEntries: [Entry] {
        switch filter {
        case .frequent: suggestions
        case .recent: recent
        case .category(let id): suggestions.filter { $0.categoryID == id }
        }
    }

    private var categories: [ItemCategory] {
        let used = Set(suggestions.map(\.categoryID))
        return catalog.categories.filter { used.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            // Ein Behälter, damit die Leiste beim Wechsel zwischen Raster und Treffern dieselbe bleibt
            // (sonst verliert das Suchfeld beim ersten Buchstaben den Fokus).
            ZStack {
                if !parsed.name.isEmpty {
                    results
                } else if layout == .list {
                    entryList
                } else {
                    grid
                }
            }
            // Suche und Filter liegen als Leiste über dem Inhalt: er läuft darunter weich aus,
            // statt an ihrer Unterkante abgeschnitten zu werden. Der Effekt des Systems reicht nur
            // bis unter die Titelleiste, deshalb zeichnet `SoftEdge` ihn für beide, und wie beim
            // System erst, wenn etwas darunter liegt.
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    #if os(macOS)
                    titleRow
                    #endif
                    searchField
                    if parsed.name.isEmpty { chips }
                }
                .background {
                    SoftEdge()
                        .opacity(isScrolled ? 1 : 0)
                        .animation(.easeOut(duration: 0.2), value: isScrolled)
                }
            }
            // Raster, Liste und Treffer sind eigene Scroll-Ansichten; die neue beginnt wieder oben.
            .onChange(of: parsed.name.isEmpty) { isScrolled = false }
            .onChange(of: layout) { isScrolled = false }
            .scrollEdgeEffectHidden(true, for: .top)
            .background(Theme.background)
            #if os(iOS)
            .navigationTitle("Hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Ansicht", selection: $layout) {
                            ForEach(Layout.allCases) { layout in
                                Label(layout.title, systemImage: layout.symbol).tag(layout)
                            }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("Ansicht", systemImage: layout.symbol)
                    }
                }
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 560, minHeight: 560, idealHeight: 640)
        #endif
        .sensoryFeedback(.impact(weight: .light), trigger: addCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: removeCount)
        .onAppear {
            suggestions = actions.suggestions(for: list)
            recent = actions.recent(for: list)
        }
    }

    #if os(macOS)
    /// Titel und Ansicht in einer Zeile, wie bei den Angeboten: die Titelleiste von macOS setzt den Titel in
    /// einem Sheet eingerückt auf einen weißen Balken.
    private var titleRow: some View {
        HStack {
            Text("Hinzufügen")
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            // Direkt umschaltbar; ein Picker im Menü wäre auf dem Mac ein Untermenü.
            Picker("Ansicht", selection: $layout) {
                ForEach(Layout.allCases) { layout in
                    Label(layout.title, systemImage: layout.symbol).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .fixedSize()
            .help("Ansicht")
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }
    #endif

    // MARK: Suche

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Suchen oder neu eingeben", text: $query, selection: $selection)
                .textFieldStyle(.plain)
                .focused($isSearching)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(submit)
            if !query.isEmpty {
                Button("Eingabe löschen", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Theme.card, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.hairline) }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    /// Der Freitext-Eintrag zur Eingabe, außer sie trifft schon genau einen Vorschlag.
    private func freeTextEntry(matches: [Entry]) -> Entry? {
        let entry = actions.entry(for: parsed.name, in: list)
        return matches.contains { $0.key == entry.key } ? nil : entry
    }

    private var results: some View {
        let matches = actions.search(parsed.name, in: suggestions)
        let counts = counts
        return List {
            ForEach(matches) { entry in
                resultRow(entry, count: counts[entry.key] ?? 0, isNew: false)
            }
            if let entry = freeTextEntry(matches: matches) {
                resultRow(entry, count: counts[entry.key] ?? 0, isNew: true)
            }
        }
        .scrollContentBackground(.hidden)
        .tracksScrolled($isScrolled)
        #if os(iOS)
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        #endif
    }

    /// Ein Treffer verhält sich wie eine Zeile der Listenansicht. Die Suche bleibt dabei stehen:
    /// so ist zu sehen, dass der Artikel jetzt auf der Liste steht.
    private func resultRow(_ entry: Entry, count: Int, isNew: Bool) -> some View {
        let quantity = parsed.quantity ?? 1
        return EntryRow(
            entry: entry,
            subtitle: isNew ? "Neu anlegen" : catalog.category(id: entry.categoryID).name,
            hint: quantity > 1 ? "+\(quantity)" : nil,
            count: count,
            // Der erste Tipp setzt die getippte Anzahl, danach zählt die Anzahl um eins hoch.
            add: { addFromSearch(entry, quantity: count > 0 ? 1 : quantity) },
            takeBack: { actions.takeBack(entry, from: list) },
            remove: { remove(entry) }
        )
        .suggestionRow(isOnList: count > 0) { remove(entry) }
    }

    /// Return fügt den obersten Treffer hinzu, sonst den Freitext.
    private func submit() {
        guard !parsed.name.isEmpty else { return }
        let matches = actions.search(parsed.name, in: suggestions)
        guard let entry = matches.first ?? freeTextEntry(matches: matches) else { return }
        add(entry, quantity: parsed.quantity ?? 1)
        isSearching = true
        // Return gibt den Fokus kurz ab und setzt dabei die Einfügemarke ans Ende; erst danach
        // lässt sich die Eingabe markieren.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            selectQuery()
        }
    }

    private func addFromSearch(_ entry: Entry, quantity: Int) {
        add(entry, quantity: quantity)
        selectQuery()
    }

    /// Markiert die Eingabe, statt sie zu leeren: der Treffer bleibt sichtbar, und wer weitertippt,
    /// ersetzt sie durch den nächsten Artikel.
    private func selectQuery() {
        guard !query.isEmpty else { return }
        selection = TextSelection(range: query.startIndex..<query.endIndex)
    }

    // MARK: Raster

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("Häufig", symbol: "star", filter: .frequent)
                if !recent.isEmpty {
                    chip("Zuletzt", symbol: "clock", filter: .recent)
                }
                ForEach(categories) { category in
                    chip(category.name, symbol: category.symbol, filter: .category(category.id))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ title: String, symbol: String, filter value: Filter) -> some View {
        let isSelected = filter == value
        return Button {
            filter = value
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? Color.accentColor : Theme.card, in: .capsule)
                .overlay { Capsule().strokeBorder(isSelected ? Color.clear : Theme.hairline) }
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var grid: some View {
        let counts = counts
        return ScrollView {
            // Ab 100 Punkt Breite: drei Kacheln pro Zeile auf dem iPhone, mehr auf iPad und Mac.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(visibleEntries) { entry in
                    EntryTile(
                        entry: entry,
                        count: counts[entry.key] ?? 0,
                        add: { add(entry, quantity: 1) },
                        takeBack: { actions.takeBack(entry, from: list) },
                        remove: { remove(entry) }
                    )
                    .contextMenu { forgetButton(for: entry) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .tracksScrolled($isScrolled)
        #if os(iOS)
        .scrollDismissesKeyboard(.immediately)
        #endif
    }

    /// Dieselben Vorschläge als Zeilen: der Name steht ungekürzt da, Minus und Anzahl rechts.
    private var entryList: some View {
        let counts = counts
        // Unter einer Kategorie stünde in jeder Zeile dasselbe.
        let showsCategory = if case .category = filter { false } else { true }
        return List(visibleEntries) { entry in
            EntryRow(
                entry: entry,
                subtitle: showsCategory ? catalog.category(id: entry.categoryID).name : nil,
                count: counts[entry.key] ?? 0,
                add: { add(entry, quantity: 1) },
                takeBack: { actions.takeBack(entry, from: list) },
                remove: { remove(entry) }
            )
            .suggestionRow(isOnList: counts[entry.key] != nil) { remove(entry) }
            .contextMenu { forgetButton(for: entry) }
        }
        .scrollContentBackground(.hidden)
        // Die Filter stehen direkt darüber; der übliche Abstand über einer Liste wäre doppelt.
        .contentMargins(.top, 0, for: .scrollContent)
        .tracksScrolled($isScrolled)
        #if os(iOS)
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        #endif
    }

    private func remove(_ entry: Entry) {
        actions.takeBack(entry, from: list, entirely: true)
        removeCount += 1
    }

    /// Nur Freitext-Artikel lassen sich vergessen; der Katalog bleibt.
    @ViewBuilder
    private func forgetButton(for entry: Entry) -> some View {
        if entry.catalogID == nil {
            Button("Aus Vorschlägen entfernen", systemImage: "trash", role: .destructive) {
                actions.forget(entry, in: list)
                suggestions.removeAll { $0.key == entry.key }
                recent.removeAll { $0.key == entry.key }
            }
        }
    }

    private func add(_ entry: Entry, quantity: Int) {
        actions.add(entry, to: list, quantity: quantity)
        addCount += 1
        // Ein neuer Freitext-Artikel soll in dieser Sitzung schon als Kachel auftauchen.
        if !suggestions.contains(where: { $0.key == entry.key }) { suggestions.insert(entry, at: 0) }
    }
}

/// Rand der Zeilen in den Listen dieses Sheets. Die Zeile setzt ihn selbst, siehe `suggestionRow`.
private enum RowMetrics {
    static let horizontal: CGFloat = 20
    static let vertical: CGFloat = 15
}

private extension View {
    /// Eine Zeile in den Listen dieses Sheets. Ohne den Rand der Liste, damit die Trennlinie über die
    /// ganze Karte läuft. Steht der Artikel auf der Liste, ist die Zeile getönt, und ein Wisch nach
    /// links nimmt ihn ganz herunter.
    func suggestionRow(isOnList: Bool, remove: @escaping () -> Void) -> some View {
        listRowInsets(EdgeInsets())
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
            .listRowBackground(Theme.card.overlay(Color.accentColor.opacity(isOnList ? 0.1 : 0)))
            .swipeActions(edge: .trailing) {
                if isOnList {
                    // Ohne die Rolle „destructive“: die Zeile bleibt ja stehen.
                    Button("Entfernen", systemImage: "minus.circle", action: remove)
                        .tint(.red)
                }
            }
    }

    /// Meldet, ob der Inhalt dieser Scroll-Ansicht unter die Kopfzeile gerutscht ist.
    func tracksScrolled(_ isScrolled: Binding<Bool>) -> some View {
        onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 1
        } action: { _, scrolled in
            isScrolled.wrappedValue = scrolled
        }
    }
}

/// Der Hintergrund der Kopfzeile: verwischt, was darunter durchläuft, und blendet nach unten aus.
private struct SoftEdge: View {
    private let fade: CGFloat = 28

    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(Theme.background.opacity(0.5))
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: fade)
                }
            }
            // Reicht nach oben unter die Titelleiste und nach unten um den Auslauf über die Leiste hinaus.
            .padding(.bottom, -fade)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }
}

/// Eine Kachel im Raster. Ein Tipp setzt den Artikel auf die Liste, ein Tipp auf die aktive Kachel
/// nimmt ihn wieder herunter. Solange er draufsteht, liegt oben links das Minus, und ein Tipp auf
/// die Anzahl oben rechts zählt eins hoch.
private struct EntryTile: View {
    let entry: Entry
    let count: Int
    let add: () -> Void
    let takeBack: () -> Void
    let remove: () -> Void

    /// Trefferfläche von Plus und Minus: größer als das Sichtbare, zusammen so breit wie die
    /// schmalste Kachel.
    private static let hitArea = CGSize(width: 38, height: 40)

    private var isOnList: Bool { count > 0 }

    var body: some View {
        Button(action: isOnList ? remove : add) {
            VStack(spacing: 6) {
                ItemIcon(name: entry.name, catalogID: entry.catalogID, categoryID: entry.categoryID,
                         custom: entry.icon, size: 72)
                TileLabel(markup: tileMarkup)
            }
            .padding(.horizontal, 4)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(isOnList ? Color.accentColor : Theme.hairline, lineWidth: isOnList ? 1.5 : 1)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(entry.name)
        .accessibilityValue(isOnList ? "\(count) auf der Liste" : "nicht auf der Liste")
        .accessibilityHint(isOnList ? "Nimmt den Artikel von der Liste" : "Setzt den Artikel auf die Liste")
        .overlay(alignment: .topTrailing) {
            if isOnList {
                Button(action: add) {
                    CountBadge(count: count)
                        .padding(4)
                        .frame(width: Self.hitArea.width, height: Self.hitArea.height, alignment: .topTrailing)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(entry.name) eins mehr")
            } else {
                // Ohne Artikel auf der Liste ist das Plus nur ein Zeichen: der Tipp geht an die Kachel.
                CountBadge(count: 0)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if isOnList {
                Button(action: takeBack) {
                    MinusBadge()
                        .padding(4)
                        .frame(width: Self.hitArea.width, height: Self.hitArea.height, alignment: .topLeading)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(entry.name) eins weniger")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.2), value: count)
    }

    private var tileMarkup: String {
        entry.catalogID.flatMap { Catalog.bundled.item(id: $0)?.tileMarkup } ?? Hyphenation.markup(entry.name)
    }
}

/// Eine Zeile der Listenansicht. Sie tippt sich wie die Kachel: ein Tipp setzt den Artikel auf die
/// Liste, der nächste nimmt ihn herunter. Solange er draufsteht, stehen rechts das Minus und die
/// Anzahl, und ein Tipp auf die Anzahl zählt eins hoch.
private struct EntryRow: View {
    let entry: Entry
    let subtitle: String?
    /// Die getippte Anzahl („+3"), solange der Artikel noch nicht auf der Liste steht.
    var hint: String?
    let count: Int
    let add: () -> Void
    let takeBack: () -> Void
    let remove: () -> Void

    /// Trefferfläche von Minus und Anzahl, größer als das Sichtbare.
    private static let hitArea = CGSize(width: 44, height: 44)

    private var isOnList: Bool { count > 0 }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: isOnList ? remove : add) {
                HStack(spacing: 12) {
                    ItemIcon(name: entry.name, catalogID: entry.catalogID, categoryID: entry.categoryID,
                             custom: entry.icon, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        if let subtitle {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    // Ohne Artikel auf der Liste ist das Plus nur ein Zeichen: der Tipp geht an die Zeile.
                    if !isOnList {
                        if let hint {
                            Text(verbatim: hint)
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                        }
                        CountBadge(count: 0, size: .large)
                    }
                }
                // Minus und Anzahl sind höher als das Icon; ohne das spränge die Zeile beim Hinzufügen.
                .frame(minHeight: Self.hitArea.height)
                .padding(.leading, RowMetrics.horizontal)
                .padding(.trailing, isOnList ? 0 : RowMetrics.horizontal)
                .padding(.vertical, RowMetrics.vertical)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(entry.name)
            .accessibilityValue(isOnList ? "\(count) auf der Liste" : "nicht auf der Liste")
            .accessibilityHint(isOnList ? "Nimmt den Artikel von der Liste" : "Setzt den Artikel auf die Liste")
            if isOnList {
                Button(action: takeBack) {
                    // Weiß: die Zeile ist hier getönt, Grau würde darauf schmutzig.
                    MinusBadge(size: .large, fill: Theme.card)
                        .frame(width: Self.hitArea.width, height: Self.hitArea.height)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(entry.name) eins weniger")
                .transition(.scale.combined(with: .opacity))
                Button(action: add) {
                    CountBadge(count: count, size: .large)
                        .frame(minWidth: Self.hitArea.width, minHeight: Self.hitArea.height, alignment: .trailing)
                        .padding(.trailing, RowMetrics.horizontal)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(entry.name) eins mehr")
            }
        }
        .animation(.snappy(duration: 0.2), value: count)
    }
}

/// Der Name unter dem Icon: höchstens zwei Zeilen, umbrochen nur an Wortfugen (siehe `TileText`).
struct TileLabel: View {
    let markup: String

    var body: some View {
        // Der unsichtbare Zweizeiler gibt die Größe vor, damit alle Kacheln gleich hoch sind.
        Text(verbatim: " \n ")
            .hidden()
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                ViewThatFits(in: .horizontal) {
                    ForEach(TileText.candidates(markup: markup), id: \.self) { text in
                        Text(text).fixedSize()
                    }
                    Text(TileText.mostCompact(markup: markup))
                        .minimumScaleFactor(0.7)
                }
                .multilineTextAlignment(.center)
                .lineLimit(2)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.primary)
    }
}
