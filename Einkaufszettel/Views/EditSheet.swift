import CoreData
import SwiftUI

/// Bearbeiten eines Artikels: Name, Anzahl, optionale Notiz, Kategorie.
struct EditSheet: View {
    @ObservedObject var item: ListItem
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var quantity: Int
    @State private var note: String
    @State private var categoryID: String

    private let catalog = Catalog.bundled

    init(item: ListItem) {
        self.item = item
        _name = State(initialValue: item.name)
        _quantity = State(initialValue: max(Int(item.quantity), 1))
        _note = State(initialValue: item.note)
        _categoryID = State(initialValue: item.categoryID)
    }

    private var actions: ShoppingActions { ShoppingActions(context: context) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Stepper(value: $quantity, in: 1...QuantityParser.maximum) {
                        LabeledContent("Anzahl") {
                            Text(verbatim: "\(quantity)").monospacedDigit()
                        }
                    }
                    TextField("Notiz (optional)", text: $note)
                }
                Section {
                    Picker("Kategorie", selection: $categoryID) {
                        ForEach(catalog.categories) { category in
                            Label(category.name, systemImage: category.symbol).tag(category.id)
                        }
                    }
                }
                Section {
                    Button("Von der Liste löschen", role: .destructive) {
                        dismiss()
                        actions.delete(item)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Bearbeiten")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        actions.update(item, name: name, quantity: quantity, note: note, categoryID: categoryID)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Deckend statt Glas: bei halber Höhe scheint sonst die Liste durch das Formular.
        .presentationBackground(Theme.background)
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
    }
}
