import CoreData
import SwiftUI

/// Die eigenen Artikel, die oft genug gekauft wurden, um ein Katalog-Icon zu verdienen, über alle
/// Listen. „Kopieren" legt sie als Text in die Zwischenablage, als Vorlage für den nächsten Bogen
/// in `design/icons/boegen.py`.
struct IconCandidatesView: View {
    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var candidates: [IconCandidate] = []
    @State private var didCopy = false

    private let catalog = Catalog.bundled

    #if os(iOS)
    private static let copyPlacement = ToolbarItemPlacement.topBarLeading
    #else
    private static let copyPlacement = ToolbarItemPlacement.cancellationAction
    #endif

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(candidates) { candidate in
                        row(candidate)
                    }
                } footer: {
                    if !candidates.isEmpty {
                        Text("Eigene Artikel, die mindestens \(ShoppingActions.iconCandidateMinimum)-mal hinzugefügt wurden.")
                    }
                }
            }
            .overlay {
                if candidates.isEmpty {
                    ContentUnavailableView(
                        "Noch keine Kandidaten",
                        systemImage: "photo.badge.plus",
                        description: Text("Eigene Artikel erscheinen hier, sobald sie \(ShoppingActions.iconCandidateMinimum)-mal hinzugefügt wurden.")
                    )
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Icon-Kandidaten")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: Self.copyPlacement) {
                    Button(didCopy ? "Kopiert" : "Kopieren", systemImage: didCopy ? "checkmark" : "doc.on.doc", action: copy)
                        .labelStyle(.titleOnly)
                        .disabled(candidates.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onAppear { candidates = ShoppingActions(context: context).iconCandidates() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private func row(_ candidate: IconCandidate) -> some View {
        HStack(spacing: 12) {
            ItemIcon(name: candidate.name, catalogID: nil, categoryID: candidate.categoryID, custom: candidate.icon, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.name)
                    .font(.body.weight(.medium))
                Text(verbatim: details(candidate))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(verbatim: "\(candidate.count)×")
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// Kategorie und die Listen, auf denen der Artikel vorkam.
    private func details(_ candidate: IconCandidate) -> String {
        ([catalog.category(id: candidate.categoryID).name] + candidate.lists).joined(separator: " · ")
    }

    /// Eine Zeile je Artikel: Name, Kategorie, Anzahl, Listen, mit Tabulator getrennt.
    private func copy() {
        let text = candidates.map { candidate in
            [candidate.name, catalog.category(id: candidate.categoryID).name, "\(candidate.count)×",
             candidate.lists.joined(separator: ", ")].joined(separator: "\t")
        }.joined(separator: "\n")
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
        didCopy = true
    }
}
