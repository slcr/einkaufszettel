import CoreData
import SwiftUI

/// Eine Liste: Artikel nach Kategorien in Laufreihenfolge, darin alphabetisch.
/// Tap hakt ab (der Artikel bleibt ausgegraut stehen), „Aufräumen" oder Herunterziehen entfernt Abgehaktes.
struct ListScreen: View {
    @ObservedObject var list: ShoppingList
    @Environment(\.managedObjectContext) private var context
    @FetchRequest private var items: FetchedResults<ListItem>

    @State private var isAdding = false
    @State private var editing: ListItem?
    @State private var checkCount = 0

    private let catalog = Catalog.bundled

    init(list: ShoppingList) {
        self.list = list
        _items = FetchRequest(
            sortDescriptors: [SortDescriptor(\ListItem.name)],
            predicate: NSPredicate(format: "list == %@", list),
            animation: .snappy
        )
    }

    private var actions: ShoppingActions { ShoppingActions(context: context) }
    private var doneCount: Int { items.count(where: \.isDone) }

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
        .overlay(alignment: .bottomTrailing) { addButton }
        #endif
        .toolbar {
            if doneCount > 0 {
                ToolbarItem(placement: .primaryAction) {
                    Button("Aufräumen", action: tidyUp)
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
                        ItemRow(item: item) {
                            actions.toggleDone(item)
                            checkCount += 1
                        }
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

    private func tidyUp() {
        withAnimation(.snappy) { _ = actions.tidyUp(list) }
    }
}

/// Eine Zeile der Liste. Die ganze Zeile ist die Schaltfläche zum Abhaken.
private struct ItemRow: View {
    @ObservedObject var item: ListItem
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isDone ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.accentColor.opacity(0.55)))
                    .contentTransition(.symbolEffect(.replace))
                ItemIcon(name: item.name, catalogID: item.catalogID, categoryID: item.categoryID)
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
                if item.quantity > 1 {
                    Text(verbatim: "\(item.quantity)×")
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(item.isDone ? .secondary : .primary)
                }
            }
            .padding(.vertical, 2)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(item.isDone ? "abgehakt" : "offen")
    }
}
