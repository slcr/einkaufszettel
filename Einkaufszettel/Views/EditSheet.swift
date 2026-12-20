import CoreData
import PhotosUI
import SwiftUI

/// Bearbeiten eines Artikels: Name, Anzahl, optionale Notiz, Kategorie. Ein Freitext-Artikel kann
/// dazu ein eigenes Bild bekommen: eines aus dem Katalog oder ein Foto.
struct EditSheet: View {
    @ObservedObject var item: ListItem
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var quantity: Int
    @State private var note: String
    @State private var categoryID: String
    @State private var icon: CustomIcon?
    @State private var isPickingIcon = false
    @State private var isPickingPhoto = false
    @State private var isTakingPhoto = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var isPreparingPhoto = false
    @State private var photoFailed = false

    private let catalog = Catalog.bundled

    init(item: ListItem) {
        self.item = item
        _name = State(initialValue: item.name)
        _quantity = State(initialValue: max(Int(item.quantity), 1))
        _note = State(initialValue: item.note)
        _categoryID = State(initialValue: item.categoryID)
        _icon = State(initialValue: item.customIcon)
    }

    private var actions: ShoppingActions { ShoppingActions(context: context) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    LabeledContent("Anzahl") { quantityControl }
                    TextField("Notiz (optional)", text: $note)
                }
                Section {
                    Picker("Kategorie", selection: $categoryID) {
                        ForEach(catalog.categories) { category in
                            Label(category.name, systemImage: category.symbol).tag(category.id)
                        }
                    }
                }
                if item.catalogID == nil {
                    Section {
                        HStack(spacing: 12) {
                            ItemIcon(name: name.isEmpty ? item.name : name, catalogID: nil, categoryID: categoryID,
                                     custom: icon, size: 52)
                            Text("Bild")
                            Spacer()
                            if isPreparingPhoto {
                                ProgressView()
                            } else {
                                iconMenu
                            }
                        }
                    } footer: {
                        Text("Die Liste merkt sich das Bild für diesen Artikel.")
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
                        actions.setIcon(icon, for: item)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isPreparingPhoto)
                }
            }
            .sheet(isPresented: $isPickingIcon) {
                IconPicker(selection: chosenCatalogIcon) { icon = .catalog($0) }
            }
            .photosPicker(isPresented: $isPickingPhoto, selection: $photoSelection, matching: .images)
            .onChange(of: photoSelection) { _, selection in
                guard let selection else { return }
                photoSelection = nil
                usePhoto { try? await selection.loadTransferable(type: Data.self) }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $isTakingPhoto) {
                CameraPicker { photo in usePhoto { photo } }
                    .ignoresSafeArea()
            }
            #endif
            .alert("Das Foto ließ sich nicht verwenden.", isPresented: $photoFailed) {
                Button("OK", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        // Deckend statt Glas: bei halber Höhe scheint sonst die Liste durch das Formular.
        .presentationBackground(Theme.background)
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
    }

    /// Minus, Anzahl, Plus wie im Hinzufügen-Sheet; auch hier zählt ein Tipp auf die Anzahl hoch.
    /// Das eigene Plus steht dabei, weil die Anzahl hier nie als Plus beginnt.
    private var quantityControl: some View {
        HStack(spacing: 0) {
            Button { quantity -= 1 } label: {
                MinusBadge(size: .large)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .disabled(quantity <= 1)
            .opacity(quantity <= 1 ? 0.4 : 1)
            .accessibilityLabel("Eins weniger")
            Button { quantity += 1 } label: {
                CountBadge(count: quantity, size: .large)
                    .frame(minWidth: 40, minHeight: 44)
                    .contentShape(.rect)
            }
            .disabled(quantity >= QuantityParser.maximum)
            .accessibilityLabel("Anzahl \(quantity)")
            .accessibilityHint("Zählt eins hoch")
            Button { quantity += 1 } label: {
                CountBadge(count: 0, size: .large)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .disabled(quantity >= QuantityParser.maximum)
            .opacity(quantity >= QuantityParser.maximum ? 0.4 : 1)
            .accessibilityLabel("Eins mehr")
        }
        .buttonStyle(.pressable)
        // Die Trefferflächen sind breiter als die Zeichen: so schließt das Plus mit dem Rand der Zeile ab.
        .padding(.trailing, -7)
        .animation(.snappy(duration: 0.2), value: quantity)
    }

    private var chosenCatalogIcon: String? {
        if case .catalog(let id) = icon { id } else { nil }
    }

    private var iconMenu: some View {
        Menu(icon == nil ? "Wählen" : "Ändern") {
            Button("Aus dem Katalog", systemImage: "square.grid.2x2") { isPickingIcon = true }
            #if os(iOS)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Foto aufnehmen", systemImage: "camera") { isTakingPhoto = true }
            }
            #endif
            Button("Foto auswählen", systemImage: "photo") { isPickingPhoto = true }
            if icon != nil {
                Divider()
                Button("Bild entfernen", systemImage: "trash", role: .destructive) { icon = nil }
            }
        }
    }

    /// Bereitet ein Foto als Bild auf (`PhotoIcon`); gesichert wird es erst mit dem Sheet.
    private func usePhoto(_ load: @escaping () async -> Data?) {
        isPreparingPhoto = true
        Task {
            defer { isPreparingPhoto = false }
            guard let data = await load(), let photo = await PhotoIcon.make(from: data) else {
                photoFailed = true
                return
            }
            icon = .photo(photo)
        }
    }
}

#if os(iOS)
/// Die Kamera des Systems für ein einzelnes Foto, geliefert als JPEG.
private struct CameraPicker: UIViewControllerRepresentable {
    let finish: (Data) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let photo = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) {
                parent.finish(photo)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif
