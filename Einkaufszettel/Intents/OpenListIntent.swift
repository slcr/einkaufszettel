import AppIntents
import Foundation

/// Öffnet die App mit einer Liste. Das Widget nutzt ihn für seine Kopfzeile: ohne eigene
/// Schaltfläche landet ein Tipp dort beim nächsten Artikel und hakt ihn ab.
/// Läuft in der App (Vordergrund), deshalb gehört die Datei zu App und Widget.
struct OpenListIntent: AppIntent {
    /// Unter diesem Schlüssel merkt sich die App die gewählte Liste (UUID).
    nonisolated static let selectionKey = "selectedList"

    static let title: LocalizedStringResource = "Liste öffnen"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Liste")
    var listID: String

    init() {}

    init(listID: String) {
        self.listID = listID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(listID, forKey: Self.selectionKey)
        return .result()
    }
}
