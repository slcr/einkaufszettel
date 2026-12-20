import CoreData
import SwiftUI

/// Eine Liste: Artikel nach Kategorien in Laufreihenfolge, darin alphabetisch.
/// Tap hakt ab (der Artikel bleibt ausgegraut stehen), „Aufräumen" oder Herunterziehen entfernt Abgehaktes.
struct ListScreen: View {
    @ObservedObject var list: ShoppingList
    @Environment(\.managedObjectContext) private var context
    @Environment(OfferStore.self) private var offerStore: OfferStore?
    @FetchRequest private var items: FetchedResults<ListItem>

    @State private var isAdding = false
    @State private var editing: ListItem?
    @State private var checkCount = 0
    @State private var barWidth: CGFloat = 0
    /// Ob „Aufräumen" in der Leiste steht. Eigener Zustand statt direkt `doneCount > 0`,
    /// damit der Wechsel immer animiert läuft und der Titel gleitet statt zu springen.
    @State private var showsTidyUp: Bool

    private let catalog = Catalog.bundled

    init(list: ShoppingList) {
        self.list = list
        _items = FetchRequest(
            sortDescriptors: [SortDescriptor(\ListItem.name)],
            predicate: NSPredicate(format: "list == %@", list),
            animation: .snappy
        )
        _showsTidyUp = State(initialValue: (list.items ?? []).contains(where: \.isDone))
    }

    private var actions: ShoppingActions { ShoppingActions(context: context) }
    private var doneCount: Int { items.count(where: \.isDone) }

    private static let tidyTitle = "Aufräumen"

    #if os(iOS)
    /// Breite eines unsichtbaren Platzhalters links von „Aufräumen".
    ///
    /// Die Leiste schiebt den Titel von selbst an den linken Rand, sobald er mittig nicht mehr
    /// neben die Knöpfe passt. Bei kurzen Listennamen passt er, also füllt der Platzhalter die
    /// Lücke bis in die Mitte – so gleitet der Titel bei jedem Namen nach links, sobald
    /// „Aufräumen" erscheint. Lange Namen brauchen ihn nicht.
    private var titleSpacerWidth: CGFloat {
        func width(_ text: String, _ weight: UIFont.Weight) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 17, weight: weight)]).width
        }
        // Titel samt Pfeil des Listenmenüs; beim Knopf zählt nur die Schrift, sein Rand
        // ist die Reserve, mit der der Platzhalter sicher in den mittigen Titel ragt.
        let title = width(list.name, .semibold) + 25
        return max(0, barWidth / 2 - title / 2 - width(Self.tidyTitle, .regular) - 24)
    }
    #endif

    private var sections: [(category: ItemCategory, items: [ListItem])] {
        Dictionary(grouping: items, by: { catalog.category(id: $0.categoryID) })
            .map { category, items in
                (category, items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
            }
            .sorted { catalog.order(ofCategory: $0.category.id) < catalog.order(ofCategory: $1.category.id) }
    }

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Noch nichts auf dem Zettel", systemImage: "basket")
                } description: {
                    Text("Füge über das Plus Artikel hinzu.")
                }
            } else {
                itemList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .navigationTitle(list.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .overlay(alignment: .bottomTrailing) { addButton }
        #endif
        .onChange(of: doneCount > 0) { _, hasDone in
            withAnimation(.snappy) { showsTidyUp = hasDone }
        }
        .toolbar {
            if showsTidyUp {
                #if os(iOS)
                if titleSpacerWidth > 0 {
                    ToolbarItem(placement: .primaryAction) {
                        Color.clear
                            .frame(width: titleSpacerWidth, height: 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Button(Self.tidyTitle, action: tidyUp)
                }
            }
            #if os(macOS)
            ToolbarItem(placement: .primaryAction) {
                Button("Artikel hinzufügen", systemImage: "plus") { isAdding = true }
                    .keyboardShortcut("n", modifiers: .command)
            }
            #endif
        }
        .sheet(isPresented: $isAdding) {
            AddSheet(list: list)
        }
        .sheet(item: $editing) { item in
            EditSheet(item: item)
        }
        .sensoryFeedback(.selection, trigger: checkCount)
    }

    private var itemList: some View {
        List {
            ForEach(sections, id: \.category.id) { section in
                Section {
                    ForEach(section.items) { item in
                        ItemRow(item: item, offerMarkets: offerMarkets(for: item)) {
                            actions.toggleDone(item)
                            checkCount += 1
                        }
                        .listRowInsets(.vertical, 9)
                        .swipeActions(edge: .trailing) {
                            Button("Löschen", systemImage: "trash", role: .destructive) { actions.delete(item) }
                        }
                        .swipeActions(edge: .leading) {
                            Button("Bearbeiten", systemImage: "pencil") { editing = item }
                                .tint(.accentColor)
                        }
                        .contextMenu {
                            Button("Bearbeiten", systemImage: "pencil") { editing = item }
                            Button("Löschen", systemImage: "trash", role: .destructive) { actions.delete(item) }
                        }
                    }
                } header: {
                    Label(section.category.name, systemImage: section.category.symbol)
                        // Sonst liest VoiceOver den Symbolnamen mit vor („Karotte").
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(section.category.name)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, 96, for: .scrollContent)
        #endif
        .scrollContentBackground(.hidden)
        .refreshable { tidyUp() }
    }

    #if os(iOS)
    private var addButton: some View {
        Button { isAdding = true } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .padding(.trailing, 20)
        .padding(.bottom, 12)
        .accessibilityLabel("Artikel hinzufügen")
    }
    #endif

    /// Gibt es den offenen Artikel gerade im Angebot, nennt die Zeile den Markt.
    private func offerMarkets(for item: ListItem) -> [Market] {
        guard !item.isDone, let offerStore else { return [] }
        let markets = offerStore.markets(forCatalogID: item.catalogID, name: item.name)
        return Market.allCases.filter(markets.contains)
    }

    private func tidyUp() {
        withAnimation(.snappy) { _ = actions.tidyUp(list) }
    }
}

/// Eine Zeile der Liste. Die ganze Zeile ist die Schaltfläche zum Abhaken.
private struct ItemRow: View {
    @ObservedObject var item: ListItem
    /// Der Markt, wenn es den Artikel gerade im Angebot gibt.
    /// Ohne Preis: das Angebot ist oft eine andere Sorte oder Packung als der Artikel auf der Liste.
    let offerMarkets: [Market]
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isDone ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.accentColor.opacity(0.55)))
                    .contentTransition(.symbolEffect(.replace))
                ItemIcon(name: item.name, catalogID: item.catalogID, categoryID: item.categoryID, custom: item.customIcon)
                    .saturation(item.isDone ? 0 : 1)
                    .opacity(item.isDone ? 0.4 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.body.weight(.medium))
                        .strikethrough(item.isDone)
                        .foregroundStyle(item.isDone ? .secondary : .primary)
                    if !item.note.isEmpty {
                        Text(item.note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if !offerMarkets.isEmpty {
                    OfferBadge(markets: offerMarkets)
                }
                if item.quantity > 1 {
                    Text(verbatim: "\(item.quantity)×")
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(item.isDone ? .secondary : .primary)
                }
            }
            .contentShape(.rect)
            // Die Trennlinie läuft von Rand zu Rand der Karte.
            .alignmentGuide(.listRowSeparatorLeading) { _ in -20 }
            .alignmentGuide(.listRowSeparatorTrailing) { $0.width + 20 }
        }
        .buttonStyle(.plain)
        .accessibilityValue(item.isDone ? "abgehakt" : "offen")
    }
}
