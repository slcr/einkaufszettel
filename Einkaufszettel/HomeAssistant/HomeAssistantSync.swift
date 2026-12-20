import CoreData
import Observation
import OSLog

/// Hält die Verbindung zu Home Assistant und gleicht ab, solange die App offen ist:
/// sofort nach jeder Änderung in der App, sonst alle paar Sekunden.
@Observable
final class HomeAssistantSync {
    enum Status: Equatable {
        /// Keine Adresse oder kein Token hinterlegt.
        case notConnected
        /// Verbunden, aber noch keine Liste zugeordnet oder noch kein Abgleich gelaufen.
        case waiting
        case synced(Date)
        case unreachable
        case unauthorized
        case failed
    }

    private(set) var status: Status = .notConnected
    private(set) var connection: HAConnection

    private let persistence: Persistence
    @ObservationIgnored private var client: HAClient?
    @ObservationIgnored private var needsSync = false
    @ObservationIgnored private var pause: Task<Void, Never>?
    private static let interval: Duration = .seconds(15)
    private static let log = Logger(subsystem: "de.chrisjahn.einkaufszettel", category: "HomeAssistant")

    init(persistence: Persistence) {
        self.persistence = persistence
        connection = HAKeychain.load() ?? HAConnection()
        if connection.isUsable {
            client = HAClient(connection: connection)
            status = .waiting
        }
        NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave, object: persistence.viewContext, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncSoon() }
        }
    }

    /// Prüft die Verbindung und merkt sie sich, wenn sie funktioniert. Liefert die To-do-Listen.
    func connect(_ connection: HAConnection) async throws -> [HAList] {
        let candidate = HAClient(connection: connection)
        let lists = try await candidate.lists()
        self.connection = connection
        client = candidate
        HAKeychain.save(connection)
        status = .waiting
        syncSoon()
        return lists
    }

    /// Vergisst Adresse und Token auf diesem Gerät. Die Zuordnung der Listen bleibt, andere Geräte gleichen weiter ab.
    func disconnect() {
        connection = HAConnection()
        client = nil
        HAKeychain.save(nil)
        status = .notConnected
    }

    func lists() async throws -> [HAList] {
        guard let client else { throw HAError.unreachable }
        return try await client.lists()
    }

    func syncSoon() {
        needsSync = true
        pause?.cancel()
    }

    /// Läuft, solange die Ansicht lebt, die sie gestartet hat.
    func run() async {
        while !Task.isCancelled {
            if needsSync {
                // Kurz sammeln: auf einen Tap folgen oft weitere.
                try? await Task.sleep(for: .milliseconds(700))
            }
            needsSync = false
            await syncAll()
            if needsSync { continue }
            let pause = Task { _ = try? await Task.sleep(for: Self.interval) }
            self.pause = pause
            await withTaskCancellationHandler { await pause.value } onCancel: { pause.cancel() }
        }
    }

    private func syncAll() async {
        guard let client else { return }
        // Ein neues Gerät soll erst wissen, was in iCloud steht, sonst importiert es alles doppelt.
        await persistence.waitForFirstImport()
        let actions = ShoppingActions(context: persistence.viewContext)
        let lists = actions.lists().filter { $0.haEntityID != nil }
        guard !lists.isEmpty else { return }
        do {
            for list in lists {
                try await HAListSync(actions: actions, client: client).run(list)
            }
            status = .synced(.now)
        } catch HAError.unreachable {
            status = .unreachable
        } catch HAError.unauthorized {
            status = .unauthorized
        } catch is CancellationError {
            return
        } catch {
            Self.log.error("Abgleich gescheitert: \(String(describing: error), privacy: .public)")
            status = .failed
        }
    }
}
