import SwiftUI

/// Auswahl eines Katalog-Icons für einen Freitext-Artikel: alle Bilder nach Kategorie, mit Suche.
struct IconPicker: View {
    /// Die Katalog-ID des Bildes, das der Artikel gerade zeigt.
    let selection: String?
    let choose: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private let catalog = Catalog.bundled

    private var sections: [(category: ItemCategory, items: [CatalogItem])] {
        let normalized = Catalog.normalize(query)
        return catalog.categories.compactMap { category in
            let items = catalog.items.filter { item in
                item.category == category.id && IconLibrary.hasIcon(item.id)
                    && (normalized.isEmpty || catalog.matchQuality(of: item.id, normalizedQuery: normalized) != nil)
            }
            return items.isEmpty ? nil : (category, items)
        }
    }

    var body: some View {
        let sections = sections
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 10) {
                    ForEach(sections, id: \.category.id) { section in
                        Section {
                            ForEach(section.items) { item in
                                tile(item)
                            }
                        } header: {
                            Label(section.category.name, systemImage: section.category.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 8)
                                // Sonst liest VoiceOver den Symbolnamen mit vor.
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(section.category.name)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .overlay {
                if sections.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .background(Theme.background)
            .searchable(text: $query, prompt: "Bild suchen")
            .navigationTitle("Bild wählen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }

    private func tile(_ item: CatalogItem) -> some View {
        let isSelected = item.id == selection
        return Button {
            choose(item.id)
            dismiss()
        } label: {
            VStack(spacing: 4) {
                ItemIcon(name: item.name, catalogID: item.id, categoryID: item.category, size: 52)
                TileLabel(markup: item.tileMarkup)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(isSelected ? Color.accentColor : Theme.hairline, lineWidth: isSelected ? 1.5 : 1)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
