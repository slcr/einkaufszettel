import CloudKit
import CoreData
import OSLog
import Security
import WidgetKit

/// Core Data + CloudKit mit zwei Stores: eigene Listen (private Datenbank) und Listen, zu denen
/// man eingeladen wurde (geteilte Datenbank). CloudKit ist die Wahrheit, alle Geräte gleichen damit ab.
/// Ohne iCloud-Konto läuft die App lokal weiter und gleicht ab, sobald eines da ist.
final class Persistence {
    enum Mode {
        /// Die App: beide Stores, mit CloudKit abgeglichen.
        case cloud
        /// Das Widget: dieselben Dateien, ohne Abgleich. Was es schreibt, steht im Verlauf des Stores;
        /// die App übernimmt es und gleicht es ab.
        case local
        /// Tests und Demo: ein Store im Speicher.
        case inMemory
    }

    static let shared = Persistence()
    /// Der Stack, mit dem die App gerade läuft (im Demo- und Testbetrieb ein anderer als `shared`).
    /// Siri und Kurzbefehle schreiben in denselben.
    static var active: Persistence {
        get { override ?? shared }
        set { override = newValue }
    }
    private static var override: Persistence?
    static let cloudContainerID = "iCloud.de.chrisjahn.einkaufszettel"
    static let appGroupID = "group.de.chrisjahn.einkaufszettel"
    private static let widgetAuthor = "widget"
    private static let log = Logger(subsystem: "de.chrisjahn.einkaufszettel", category: "Store")

    let mode: Mode
    let container: NSPersistentCloudKitContainer
    /// Die Stores gleichen mit iCloud ab. Nein im Speicherbetrieb, im Widget und wenn die Signatur
    /// keine iCloud-Berechtigung hat (z. B. per Sideloadly installiert); Teilen gibt es dann nicht.
    let isCloudEnabled: Bool
    /// Eigene Listen. `nil` im Speicherbetrieb (Tests, Demo): dort gibt es nur einen Store.
    private(set) var privateStore: NSPersistentStore?
    /// Listen anderer, zu denen man eingeladen wurde.
    private(set) var sharedStore: NSPersistentStore?
    /// Der erste Abgleich seit dem Start ist durch (oder es gibt keinen).
    private(set) var hasImported = false
    /// Bis hierhin ist der Verlauf des Stores schon übernommen, siehe `mergeWidgetChanges`.
    private var historyToken: NSPersistentHistoryToken?
    private var widgetReload: Task<Void, Never>?
    /// Freigabe-Zonen, für die in diesem Lauf schon ein Reparaturversuch lief.
    private var repairedZones: Set<CKRecordZone.ID> = []

    var viewContext: NSManagedObjectContext { container.viewContext }

    /// Einmal geladen und geteilt, sonst melden mehrere Container (Tests) doppelte Entitäten.
    static let model: NSManagedObjectModel = {
        guard let url = Bundle(for: ShoppingList.self).url(forResource: "Einkaufszettel", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: url)
        else { fatalError("Datenmodell Einkaufszettel.momd fehlt im Bundle") }
        return model
    }()

    init(_ mode: Mode = .cloud) {
        self.mode = mode
        // Ohne Berechtigung für den iCloud-Container (z. B. per Sideloadly mit fremder Apple-ID signiert)
        // gar nicht erst mit CloudKit anfangen: die App läuft dann lokal.
        let wantsCloud = mode == .cloud && CloudEntitlement.isGranted(for: Self.cloudContainerID)
        if mode == .cloud && !wantsCloud {
            Diagnostics.note("iCloud: keine Berechtigung für \(Self.cloudContainerID), die App läuft lokal")
        }
        // Der Reihe nach versuchen: wie gewünscht, dann ohne Abgleich, zuletzt im Speicher.
        // Lieber eine App ohne iCloud oder ohne gespeicherte Daten als eine, die beim Start abstürzt.
        var attempts: [(folder: URL?, mirrored: Bool)] = []
        if mode != .inMemory {
            let folder = Self.storeFolder
            attempts.append((folder, wantsCloud))
            if wantsCloud { attempts.append((folder, false)) }
        }
        attempts.append((nil, false))

        var result: (container: NSPersistentCloudKitContainer, privateURL: URL?, sharedURL: URL?, mirrored: Bool)?
        for attempt in attempts {
            let container = NSPersistentCloudKitContainer(name: "Einkaufszettel", managedObjectModel: Self.model)
            var privateURL: URL?
            var sharedURL: URL?
            if let folder = attempt.folder {
                let privateDescription = Self.description(
                    url: folder.appendingPathComponent("Einkaufszettel.sqlite"), scope: .private, mirrored: attempt.mirrored)
                let sharedDescription = Self.description(
                    url: folder.appendingPathComponent("Einkaufszettel-geteilt.sqlite"), scope: .shared, mirrored: attempt.mirrored)
                container.persistentStoreDescriptions = [privateDescription, sharedDescription]
                (privateURL, sharedURL) = (privateDescription.url, sharedDescription.url)
            } else {
                let description = NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))
                description.cloudKitContainerOptions = nil
                container.persistentStoreDescriptions = [description]
            }
            var failure: Error?
            container.loadPersistentStores { _, error in
                if let error { failure = error }
            }
            if let failure {
                Self.log.error("Store nicht geladen (\(attempt.folder?.path ?? "Speicher", privacy: .public), iCloud \(attempt.mirrored)): \(failure.localizedDescription, privacy: .public)")
                Diagnostics.note("Store nicht geladen (iCloud \(attempt.mirrored)): \(Diagnostics.describe(failure))")
                continue
            }
            result = (container, privateURL, sharedURL, attempt.mirrored)
            break
        }
        guard let result else { fatalError("Nicht einmal ein Store im Speicher ließ sich laden") }
        container = result.container
        isCloudEnabled = result.mirrored
        let coordinator = container.persistentStoreCoordinator
        privateStore = result.privateURL.flatMap { coordinator.persistentStore(for: $0) }
        sharedStore = result.sharedURL.flatMap { coordinator.persistentStore(for: $0) }
        viewContext.automaticallyMergesChangesFromParent = true
        viewContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        viewContext.transactionAuthor = mode == .local ? Self.widgetAuthor : "app"
        if mode == .cloud && privateStore != nil { observeStoreChanges() }
        if isCloudEnabled {
            observeImports()
        } else {
            hasImported = true
        }
    }

    /// Der Ordner der App-Gruppe, damit das Widget dieselben Dateien öffnen kann. Fehlt die Gruppe in
    /// der Signatur (oder verbietet die Sandbox den Ordner), liegt der Store im eigenen Ordner der App.
    private static var storeFolder: URL {
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID),
           (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
           FileManager.default.isWritableFile(atPath: folder.path) {
            return folder
        }
        let fallback = NSPersistentContainer.defaultDirectoryURL()
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    /// Der Verlauf läuft immer mit: CloudKit braucht ihn, und über ihn erfährt die App, was das Widget schrieb.
    private static func description(url: URL, scope: CKDatabase.Scope, mirrored: Bool) -> NSPersistentStoreDescription {
        let description = NSPersistentStoreDescription(url: url)
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        if mirrored {
            let options = NSPersistentCloudKitContainerOptions(containerIdentifier: cloudContainerID)
            options.databaseScope = scope
            description.cloudKitContainerOptions = options
        } else {
            description.cloudKitContainerOptions = nil
        }
        return description
    }

    // MARK: Widget

    /// Jede Änderung am Store, egal von wem: das Widget neu zeichnen und übernehmen, was es selbst schrieb.
    private func observeStoreChanges() {
        let coordinator = container.persistentStoreCoordinator
        historyToken = coordinator.currentPersistentHistoryToken(fromStores: nil)
        NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: coordinator, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.mergeWidgetChanges()
                self?.reloadWidgetsSoon()
            }
        }
    }

    /// Übernimmt, was das Widget abgehakt hat. Von selbst bemerkt der View-Kontext nur, was die App
    /// selbst oder der Abgleich schreibt; Änderungen eines anderen Prozesses stehen im Verlauf.
    func mergeWidgetChanges() {
        guard mode == .cloud else { return }
        // Erst den neuen Stand merken, dann lesen: was dazwischen kommt, wird höchstens doppelt übernommen.
        let newest = container.persistentStoreCoordinator.currentPersistentHistoryToken(fromStores: nil)
        let request = NSPersistentHistoryChangeRequest.fetchHistory(after: historyToken)
        if let transactions = NSPersistentHistoryTransaction.fetchRequest {
            transactions.predicate = NSPredicate(format: "author == %@", Self.widgetAuthor)
            request.fetchRequest = transactions
        }
        historyToken = newest
        let transactions: [NSPersistentHistoryTransaction]
        do {
            let result = try viewContext.execute(request) as? NSPersistentHistoryResult
            transactions = result?.result as? [NSPersistentHistoryTransaction] ?? []
        } catch {
            Self.log.error("Verlauf nicht lesbar: \(error.localizedDescription, privacy: .public)")
            return
        }
        Self.log.debug("Verlauf: \(transactions.count) Änderungen vom Widget")
        for transaction in transactions {
            // Die Variante für fremde Schreiber: sie verwirft auch die zwischengespeicherten Zeilen,
            // sonst liest der Kontext nach dem Auffrischen wieder den alten Stand.
            NSManagedObjectContext.mergeChanges(
                fromRemoteContextSave: transaction.objectIDNotification().userInfo ?? [:], into: [viewContext])
        }
    }

    /// Nach einem Abgleich kommen viele Meldungen kurz hintereinander; einmal neu zeichnen reicht.
    private func reloadWidgetsSoon() {
        widgetReload?.cancel()
        widgetReload = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: Erster Abgleich

    private func observeImports() {
        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: container, queue: .main
        ) { [weak self] notification in
            let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event
            guard let event, event.endDate != nil else { return }
            MainActor.assumeIsolated {
                self?.record(event)
                if event.type == .import { self?.hasImported = true }
            }
        }
    }

    private func record(_ event: NSPersistentCloudKitContainer.Event) {
        let kind = switch event.type {
        case .setup: "Einrichten"
        case .import: "Import"
        case .export: "Export"
        @unknown default: "Ereignis"
        }
        let store = event.storeIdentifier == sharedStore?.identifier ? "geteilt" : "privat"
        let outcome = event.error.map { "FEHLER \(Diagnostics.describe($0))" } ?? (event.succeeded ? "ok" : "ohne Erfolg")
        Diagnostics.note("iCloud \(kind) (\(store)): \(outcome)")
        if event.type == .import, let error = event.error { repairMissingShareZones(reportedBy: error) }
    }

    /// Kennt der Store eine Freigabe-Zone, die es in iCloud nicht gibt (die App wurde beendet, während
    /// die Freigabe entstand), scheitert daran jeder Import, und hochgeladen wird auch nichts mehr.
    /// Die Zone anzulegen löst das: der Import läuft wieder durch, der Export holt die Freigabe nach.
    private func repairMissingShareZones(reportedBy error: Error) {
        guard let partial = (error as? CKError)?.partialErrorsByItemID else { return }
        let missing = partial.compactMap { item, error -> CKRecordZone.ID? in
            guard let zoneID = item as? CKRecordZone.ID,
                  (error as? CKError)?.code == .zoneNotFound,
                  zoneID.zoneName.hasPrefix("com.apple.coredata.cloudkit.share."),
                  zoneID.ownerName == CKCurrentUserDefaultName,
                  !repairedZones.contains(zoneID)
            else { return nil }
            return zoneID
        }
        guard !missing.isEmpty else { return }
        repairedZones.formUnion(missing)
        let database = CKContainer(identifier: Self.cloudContainerID).privateCloudDatabase
        Task {
            do {
                let (saved, _) = try await database.modifyRecordZones(
                    saving: missing.map { CKRecordZone(zoneID: $0) }, deleting: [])
                let failures = saved.values.compactMap { result -> String? in
                    if case .failure(let error) = result { Diagnostics.describe(error) } else { nil }
                }
                Diagnostics.note(failures.isEmpty
                    ? "iCloud: fehlende Freigabe-Zone angelegt (\(missing.count))"
                    : "iCloud: Freigabe-Zone anlegen FEHLER \(failures.joined(separator: "; "))")
            } catch {
                Diagnostics.note("iCloud: Freigabe-Zone anlegen FEHLER \(Diagnostics.describe(error))")
            }
        }
    }

    /// Wartet auf den ersten Abgleich, höchstens `timeout`. Ein neues Gerät soll erst sehen, welche
    /// Listen es in iCloud schon gibt, bevor es selbst „Einkauf" anlegt (sonst gäbe es die Liste doppelt).
    /// Ohne iCloud-Konto kommt kein Abgleich; dann geht es sofort weiter.
    func waitForFirstImport(timeout: Duration = .seconds(8)) async {
        guard !hasImported else { return }
        let status = try? await CKContainer(identifier: Self.cloudContainerID).accountStatus()
        guard status == .available else { return }
        let deadline = ContinuousClock.now + timeout
        while !hasImported, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }
}

extension NSManagedObjectContext {
    /// Speichert, falls es Änderungen gibt. Ein Fehler hier ist ein Programmierfehler
    /// (ungültiges Objekt), kein Zustand, den der Nutzer beheben könnte.
    func saveIfNeeded() {
        guard hasChanges else { return }
        do {
            try save()
        } catch {
            assertionFailure("Speichern fehlgeschlagen: \(error)")
            rollback()
        }
    }

    /// Legt ein neues Objekt in den Store seines Besitzers (und damit in dieselbe CloudKit-Zone).
    /// Ohne das landet es im ersten Store, und eine Beziehung über zwei Stores scheitert beim Speichern.
    func place(_ object: NSManagedObject, nextTo owner: NSManagedObject) {
        if let store = owner.objectID.persistentStore { assign(object, to: store) }
    }

    /// Legt ein neues Objekt in den Store der eigenen Listen. Im Speicherbetrieb gibt es nur einen Store.
    func placeInPrivateStore(_ object: NSManagedObject) {
        let stores = persistentStoreCoordinator?.persistentStores ?? []
        guard stores.count > 1 else { return }
        // Der private Store ist der erste geladene (siehe `Persistence.init`).
        if let store = stores.first(where: { $0.url?.lastPathComponent == "Einkaufszettel.sqlite" }) {
            assign(object, to: store)
        }
    }
}

/// Darf die App den iCloud-Container benutzen? `CKContainer` bricht ohne die Berechtigung hart ab,
/// deshalb vorher nachsehen.
nonisolated enum CloudEntitlement {
    private static let key = "com.apple.developer.icloud-container-identifiers"

    static func isGranted(for containerID: String) -> Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, key as CFString, nil)
        else { return false }
        return (value as? [String])?.contains(containerID) ?? false
        #elseif targetEnvironment(simulator)
        return true
        #else
        // App Store und TestFlight haben kein Profil im Bundle; die Berechtigung kommt dann von Apple.
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url)
        else { return true }
        // Das Profil ist signiert (CMS); die Property-List steht als Klartext darin.
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return false }
        return (entitlements[key] as? [String])?.contains(containerID) ?? false
        #endif
    }
}
