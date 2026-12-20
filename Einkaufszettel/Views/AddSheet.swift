import CoreData
import SwiftUI

/// Hinzufügen: ein Raster der Artikel nach Häufigkeit dieser Liste. Ein Tap setzt den Artikel auf die
/// Liste, der nächste nimmt ihn wieder herunter; die Anzahl ändern Plus und Minus auf der Kachel.
/// Beim Tippen wird daraus eine Trefferliste; „3 Milch" setzt die Anzahl, Unbekanntes wird ein
/// Freitext-Artikel.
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
    @FocusState private var isSearching: Bool

    private let catalog = Catalog.bundled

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
                if parsed.name.isEmpty {
                    grid
                } else {
                    results
                }
            }
            // Suche und Filter liegen als Leiste über dem Inhalt: er läuft darunter weich aus,
            // statt an ihrer Unterkante abgeschnitten zu werden. Der Effekt des Systems reicht nur
            // bis unter die Titelleiste, deshalb zeichnet `SoftEdge` ihn für beide.
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    searchField
                    if parsed.name.isEmpty { chips }
                }
                .background { SoftEdge() }
            }
            .scrollEdgeEffectHidden(true, for: .top)
            .background(Theme.background)
            .navigationTitle("Hinzufügen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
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

    // MARK: Suche

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Suchen oder neu eingeben", text: $query)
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
        #if os(iOS)
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        #endif
    }

    private func resultRow(_ entry: Entry, count: Int, isNew: Bool) -> some View {
        Button { add(entry, quantity: parsed.quantity ?? 1, clearsQuery: true) } label: {
            HStack(spacing: 12) {
                ItemIcon(name: entry.name, catalogID: entry.catalogID, categoryID: entry.categoryID, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(isNew ? "Neu anlegen" : catalog.category(id: entry.categoryID).name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let quantity = parsed.quantity, quantity > 1 {
                    Text(verbatim: "+\(quantity)")
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                }
                CountBadge(count: count)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Return fügt den obersten Treffer hinzu, sonst den Freitext.
    private func submit() {
        guard !parsed.name.isEmpty else { return }
        let matches = actions.search(parsed.name, in: suggestions)
        guard let entry = matches.first ?? freeTextEntry(matches: matches) else { return }
        add(entry, quantity: parsed.quantity ?? 1, clearsQuery: true)
        isSearching = true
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 10) {
                ForEach(visibleEntries) { entry in
                    EntryTile(
                        entry: entry,
                        count: counts[entry.key] ?? 0,
                        add: { add(entry, quantity: 1, clearsQuery: false) },
                        takeBack: { actions.takeBack(entry, from: list) },
                        remove: {
                            actions.takeBack(entry, from: list, entirely: true)
                            removeCount += 1
                        }
                    )
                    .contextMenu {
                        if entry.catalogID == nil {
                            Button("Aus Vorschlägen entfernen", systemImage: "trash", role: .destructive) {
                                actions.forget(entry, in: list)
                                suggestions.removeAll { $0.key == entry.key }
                                recent.removeAll { $0.key == entry.key }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.immediately)
        #endif
    }

    private func add(_ entry: Entry, quantity: Int, clearsQuery: Bool) {
        actions.add(entry, to: list, quantity: quantity)
        addCount += 1
        // Ein neuer Freitext-Artikel soll in dieser Sitzung schon als Kachel auftauchen.
        if !suggestions.contains(where: { $0.key == entry.key }) { suggestions.insert(entry, at: 0) }
        if clearsQuery { query = "" }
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
                ItemIcon(name: entry.name, catalogID: entry.catalogID, categoryID: entry.categoryID, size: 58)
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
                    Image(systemName: "minus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.black.opacity(0.06), in: .circle)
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

/// Der Name unter dem Icon: höchstens zwei Zeilen, umbrochen nur an Wortfugen (siehe `TileText`).
private struct TileLabel: View {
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

/// Plus, solange der Artikel nicht auf der Liste steht, sonst seine Anzahl.
private struct CountBadge: View {
    let count: Int

    var body: some View {
        Group {
            if count > 0 {
                Text(verbatim: "\(count)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(.white)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Color.accentColor, in: .capsule)
            } else {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 22, height: 22)
                    .background(Color.accentColor.opacity(0.12), in: .circle)
            }
        }
        .accessibilityHidden(true)
    }
}
