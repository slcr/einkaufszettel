import AppIntents
import CloudKit
import CoreData
import SwiftUI

@main
struct EinkaufszettelApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    private let persistence: Persistence
    /// Nur mit CloudKit-Stores; im Speicherbetrieb (Tests, Demo) gibt es nichts zu teilen.
    private let sharing: ListSharing?
    /// Ebenfalls nur im echten Betrieb: Tests und Demo sollen kein Home Assistant ansprechen.
    private let homeAssistant: HomeAssistantSync?
    /// Tests gehen nicht ins Netz; die Demo lädt die echten Angebote, merkt sie sich aber nicht.
    private let offers: OfferStore?

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        var demo = false
        #if DEBUG
        // `-demo` startet mit Beispieldaten im Speicher, für Screenshots und UI-Prüfung.
        demo = arguments.contains("-demo")
        #endif
        if demo || isTesting {
            // Tests laufen in der App; sie sollen weder den echten Store noch iCloud anfassen.
            persistence = Persistence(.inMemory)
            sharing = nil
            homeAssistant = nil
            offers = isTesting ? nil : OfferStore(cacheURL: nil)
            #if DEBUG
            if demo { DemoData.fill(persistence.viewContext) }
            #endif
        } else {
            persistence = .shared
            // Ohne iCloud-Berechtigung (z. B. per Sideloadly installiert) gibt es nichts zu teilen.
            sharing = persistence.isCloudEnabled ? ListSharing(persistence: persistence) : nil
            homeAssistant = HomeAssistantSync(persistence: persistence)
            offers = OfferStore()
        }
        Persistence.active = persistence
        // Macht Siri die Artikelnamen bekannt, damit „Milch auf den Einkaufszettel" in einem Satz geht.
        EinkaufszettelShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            RootView(persistence: persistence)
                .environment(\.managedObjectContext, persistence.viewContext)
                .environment(sharing)
                .environment(homeAssistant)
                .environment(offers)
                .preferredColorScheme(.light)
        }
        #if os(macOS)
        .defaultSize(width: 880, height: 640)
        #endif

        #if os(macOS)
        Settings {
            if let homeAssistant {
                HomeAssistantSettings()
                    .environment(\.managedObjectContext, persistence.viewContext)
                    .environment(homeAssistant)
                    .frame(width: 480)
                    .preferredColorScheme(.light)
            }
        }
        #endif
    }
}

// MARK: Einladungen annehmen

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        ListSharing.current?.accept(metadata)
    }
}
#else
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Bekommt die Einladung, wenn jemand den Link zu einer geteilten Liste öffnet.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            ListSharing.current?.accept(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        ListSharing.current?.accept(cloudKitShareMetadata)
    }
}
#endif

#if DEBUG
enum DemoData {
    static func fill(_ context: NSManagedObjectContext) {
        let actions = ShoppingActions(context: context)
        let list = actions.createList(named: ShoppingActions.defaultListName)
        let drugstore = actions.createList(named: "Drogerie")
        // Ein eigener Artikel, oft genug gekauft für die Icon-Kandidaten; der dritte Kauf steht noch drauf.
        for purchase in 1...3 {
            let floss = actions.add(actions.entry(for: "Zahnseide", in: drugstore), to: drugstore)
            guard purchase < 3 else { break }
            actions.toggleDone(floss)
            actions.tidyUp(drugstore)
        }
        for (text, quantity) in [("Milch", 2), ("Eier", 1), ("Bananen", 1), ("Paprika", 3), ("Brot", 1),
                                 ("Spülmaschinentabs", 1), ("Toilettenpapier", 1), ("Hafermilch", 1)] {
            actions.add(actions.entry(for: text, in: list), to: list, quantity: quantity)
        }
        if let eggs = list.items?.first(where: { $0.key == "eier" }) { actions.toggleDone(eggs) }
        if let milk = list.items?.first(where: { $0.key == "milch" }) {
            actions.update(milk, name: milk.name, quantity: 2, note: "3,8 % · Bio", categoryID: milk.categoryID)
        }
    }
}
#endif
