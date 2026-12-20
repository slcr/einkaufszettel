import CloudKit
import CoreData
import Observation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Teilen einer Liste über einen CloudKit-Link und Annehmen von Einladungen.
/// Geteilt wird die Liste mit allem, was an ihr hängt (Artikel und Gelerntes). Alle Teilnehmer
/// dürfen schreiben; löschen kann nur, wem die Liste gehört.
@Observable
final class ListSharing: NSObject {
    /// Für die App-Delegates, die Einladungen vom System gereicht bekommen.
    static private(set) var current: ListSharing?

    let persistence: Persistence
    var errorMessage: String?
    private(set) var isAccepting = false
    /// Die Freigabe entsteht gerade: Core Data legt sie in iCloud an, das dauert einige Sekunden.
    private(set) var isPreparing = false
    /// Zählt hoch, wenn sich an Freigaben etwas geändert hat; Views lesen ihren Stand dann neu.
    private(set) var revision = 0

    /// Der Store der Liste, deren Freigabe gerade offen ist.
    @ObservationIgnored private var presentedStore: NSPersistentStore?
    @ObservationIgnored private var presentedTitle = ""

    init(persistence: Persistence) {
        self.persistence = persistence
        super.init()
        Self.current = self
    }

    private var cloudContainer: CKContainer { CKContainer(identifier: Persistence.cloudContainerID) }

    /// Was gerade läuft, als Text für die Anzeige.
    var activity: String? {
        if isPreparing { return "Freigabe wird vorbereitet …" }
        if isAccepting { return "Einladung wird angenommen …" }
        return nil
    }

    /// Die Liste gehört jemand anderem; man ist eingeladen.
    func isParticipant(_ list: ShoppingList) -> Bool {
        guard let store = persistence.sharedStore else { return false }
        return list.objectID.persistentStore == store
    }

    func isShared(_ list: ShoppingList) -> Bool {
        isParticipant(list) || existingShare(for: list) != nil
    }

    private func existingShare(for list: ShoppingList) -> CKShare? {
        (try? persistence.container.fetchShares(matching: [list.objectID]))?[list.objectID]
    }

    /// Öffnet das Teilen-Fenster des Systems: einladen, Teilnehmer ansehen, Freigabe beenden oder
    /// (als Teilnehmer) die Liste verlassen.
    func present(for list: ShoppingList) async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        let status = try? await cloudContainer.accountStatus()
        guard status == .available else {
            Diagnostics.note("Teilen: kein iCloud-Konto (Status \(status?.rawValue ?? -1))")
            errorMessage = "Kein iCloud-Konto aktiv. Melde dich in den Einstellungen bei iCloud an, um Listen zu teilen."
            return
        }
        do {
            var share: CKShare
            if let existing = existingShare(for: list) {
                Diagnostics.note("Teilen: Freigabe besteht schon, Link \(existing.url == nil ? "fehlt" : "vorhanden")")
                share = existing
            } else {
                Diagnostics.note("Teilen: lege Freigabe an")
                share = try await Self.makeShare(for: list.objectID, in: persistence.container)
                Diagnostics.note("Teilen: Freigabe angelegt, Link \(share.url == nil ? "fehlt" : "vorhanden")")
            }
            // Ohne Link ist die Freigabe noch nicht in iCloud: das Teilen-Fenster hätte nichts zu
            // verschicken, und Nachrichten zeigt dann nur einen Dreher.
            guard share.url != nil else {
                errorMessage = "Die Freigabe ist noch nicht in iCloud angekommen. Versuch es in ein paar Sekunden noch einmal."
                return
            }
            // Titel und Bild für die Vorschau beim Empfänger; ändern darf sie nur, wem die Liste gehört.
            if !isParticipant(list), share[CKShare.SystemFieldKey.title] as? String != list.name,
               let store = list.objectID.persistentStore {
                share[CKShare.SystemFieldKey.title] = list.name
                share[CKShare.SystemFieldKey.thumbnailImageData] = Self.thumbnail
                do {
                    share = try await Self.persist(share, in: store, of: persistence.container)
                } catch {
                    Diagnostics.note("Teilen: Titel nicht gesichert, \(Diagnostics.describe(error))")
                }
            }
            presentedStore = list.objectID.persistentStore
            presentedTitle = list.name
            show(share)
        } catch {
            Diagnostics.note("Teilen: FEHLER \(Diagnostics.describe(error))")
            errorMessage = "Teilen fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    /// `share` wartet selbst auf iCloud und hält dabei seinen Thread an (am Gerät rund zehn Sekunden).
    /// Deshalb läuft es abseits des Hauptthreads, mit einem eigenen Kontext für das Objekt.
    private nonisolated static func makeShare(
        for id: NSManagedObjectID, in container: NSPersistentCloudKitContainer
    ) async throws -> CKShare {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let context = container.newBackgroundContext()
                context.performAndWait {
                    container.share([context.object(with: id)], to: nil) { _, share, _, error in
                        if let share {
                            continuation.resume(returning: share)
                        } else {
                            continuation.resume(throwing: error ?? CocoaError(.coreData))
                        }
                    }
                }
            }
        }
    }

    /// Wie `share` wartet auch das auf iCloud.
    private nonisolated static func persist(
        _ share: CKShare, in store: NSPersistentStore, of container: NSPersistentCloudKitContainer
    ) async throws -> CKShare {
        nonisolated(unsafe) let store = store
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                container.persistUpdatedShare(share, in: store) { saved, error in
                    if let saved {
                        continuation.resume(returning: saved)
                    } else {
                        continuation.resume(throwing: error ?? CocoaError(.coreData))
                    }
                }
            }
        }
    }

    /// Das Bild in der Vorschau des Links: die Tüte des App-Icons.
    private nonisolated static let thumbnail: Data? = Bundle.main
        .url(forResource: "TeilenVorschau", withExtension: "png")
        .flatMap { try? Data(contentsOf: $0) }

    /// Nimmt eine Einladung an (Link aus Nachrichten oder Mail). Die Liste erscheint nach dem Abgleich.
    func accept(_ metadata: CKShare.Metadata) {
        guard let store = persistence.sharedStore else { return }
        isAccepting = true
        Diagnostics.note("Einladung: nehme an")
        persistence.container.acceptShareInvitations(from: [metadata], into: store) { _, error in
            let message = error?.localizedDescription
            Diagnostics.note("Einladung: \(error.map { "FEHLER \(Diagnostics.describe($0))" } ?? "angenommen")")
            Task { @MainActor in
                self.isAccepting = false
                if let message { self.errorMessage = "Einladung konnte nicht angenommen werden: \(message)" }
                self.revision += 1
            }
        }
    }

    fileprivate func didSave(_ share: CKShare) {
        if let store = presentedStore {
            persistence.container.persistUpdatedShare(share, in: store) { _, _ in }
        }
        revision += 1
    }

    fileprivate func didStopSharing(_ share: CKShare) {
        // Wer eine fremde Liste verlässt, behält keine Kopie. Die eigene Liste bleibt beim Beenden
        // der Freigabe erhalten und ist danach wieder privat.
        if let store = presentedStore, store == persistence.sharedStore {
            persistence.container.purgeObjectsAndRecordsInZone(with: share.recordID.zoneID, in: store) { _, _ in }
        }
        revision += 1
    }

    fileprivate func didFail(_ error: Error) {
        Diagnostics.note("Teilen-Fenster: FEHLER \(Diagnostics.describe(error))")
        errorMessage = "Teilen fehlgeschlagen: \(error.localizedDescription)"
    }
}

#if canImport(UIKit)
extension ListSharing: UICloudSharingControllerDelegate {
    private func show(_ share: CKShare) {
        let controller = UICloudSharingController(share: share, container: cloudContainer)
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        controller.delegate = self
        controller.modalPresentationStyle = .formSheet
        guard let presenter = Self.topViewController() else {
            Diagnostics.note("Teilen-Fenster: kein Fenster zum Anzeigen gefunden")
            errorMessage = "Das Teilen-Fenster ließ sich nicht öffnen."
            return
        }
        Diagnostics.note("Teilen-Fenster: wird gezeigt")
        presenter.present(controller, animated: true)
    }

    func itemTitle(for csc: UICloudSharingController) -> String? { presentedTitle }

    func itemThumbnailData(for csc: UICloudSharingController) -> Data? { Self.thumbnail }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        didFail(error)
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
        Diagnostics.note("Teilen-Fenster: Freigabe gesichert")
        if let share = csc.share { didSave(share) }
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        if let share = csc.share { didStopSharing(share) }
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var controller = scene?.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        return controller
    }
}
#else
extension ListSharing: NSCloudSharingServiceDelegate {
    private func show(_ share: CKShare) {
        let provider = NSItemProvider()
        provider.registerCloudKitShare(share, container: cloudContainer)
        guard let service = NSSharingService(named: .cloudSharing) else {
            errorMessage = "Teilen ist auf diesem Mac nicht verfügbar."
            return
        }
        service.delegate = self
        service.subject = presentedTitle
        service.perform(withItems: [provider])
    }

    func options(for cloudKitSharingService: NSSharingService, share provider: NSItemProvider) -> NSSharingService.CloudKitOptions {
        [.allowReadWrite, .allowPrivate]
    }

    func sharingService(_ sharingService: NSSharingService, didSave share: CKShare) {
        didSave(share)
    }

    func sharingService(_ sharingService: NSSharingService, didStopSharing share: CKShare) {
        didStopSharing(share)
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        // Abbrechen ist kein Fehler.
        if (error as? CocoaError)?.code == .userCancelled { return }
        didFail(error)
    }
}
#endif
