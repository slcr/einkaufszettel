import AppIntents
import SwiftUI
import WidgetKit

/// Das Widget: eine Liste zum Abhaken. Welche, wählt man beim Bearbeiten des Widgets.
@main
struct ListWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Liste", intent: SelectListIntent.self, provider: ListProvider()) { entry in
            ListWidgetView(entry: entry)
                .containerBackground(Theme.background, for: .widget)
        }
        .configurationDisplayName("Einkaufszettel")
        .description("Zeigt eine Liste. Tippen hakt ab.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Der Stand einer Liste, wie das Widget ihn zeichnet.
nonisolated struct ListEntry: TimelineEntry {
    struct Row: Identifiable, Hashable {
        /// Adresse des Artikels im Store, für `ToggleItemIntent`.
        let id: String
        let name: String
        let catalogID: String?
        let categoryID: String
        var icon: CustomIcon?
        let quantity: Int
        let isDone: Bool
    }

    let date: Date
    /// UUID der Liste, für den Sprung in die App.
    let listID: String?
    let listName: String
    /// Offenes zuerst, siehe `ShoppingActions.widgetOrder`.
    let rows: [Row]

    var openCount: Int { rows.count { !$0.isDone } }

    /// Für die Galerie und solange noch nichts geladen ist.
    static let sample = ListEntry(date: .now, listID: nil, listName: ShoppingActions.defaultListName, rows: [
        Row(id: "1", name: "Bananen", catalogID: "bananen", categoryID: "obst-gemuese", quantity: 1, isDone: false),
        Row(id: "2", name: "Brot", catalogID: "brot", categoryID: "brot", quantity: 1, isDone: false),
        Row(id: "3", name: "Milch", catalogID: "milch", categoryID: "kuehlregal", quantity: 2, isDone: false),
        Row(id: "4", name: "Eier", catalogID: "eier", categoryID: "kuehlregal", quantity: 1, isDone: true),
    ])
}

nonisolated struct ListProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ListEntry { .sample }

    func snapshot(for configuration: SelectListIntent, in context: Context) async -> ListEntry {
        if context.isPreview { return .sample }
        return await WidgetStore.entry(listID: configuration.list?.id)
    }

    /// Ein Stand ohne Ablauf: die App zeichnet das Widget nach jeder Änderung neu, das Abhaken ebenso.
    func timeline(for configuration: SelectListIntent, in context: Context) async -> Timeline<ListEntry> {
        Timeline(entries: [await WidgetStore.entry(listID: configuration.list?.id)], policy: .never)
    }
}

/// Der Zugang des Widgets zu den Listen der App.
enum WidgetStore {
    /// Jedes Mal frisch geöffnet: so steht fest, dass zu sehen ist, was die App zuletzt geschrieben hat.
    private static func open() -> ShoppingActions {
        ShoppingActions(context: Persistence(.local).viewContext)
    }

    static func entry(listID: String?) -> ListEntry {
        let actions = open()
        guard let list = actions.list(forWidget: listID) else {
            return ListEntry(date: .now, listID: nil, listName: ShoppingActions.defaultListName, rows: [])
        }
        let rows = actions.widgetOrder(of: list).map { item in
            ListEntry.Row(id: item.objectID.uriRepresentation().absoluteString, name: item.name,
                          catalogID: item.catalogID, categoryID: item.categoryID, icon: item.customIcon,
                          quantity: Int(item.quantity), isDone: item.isDone)
        }
        return ListEntry(date: .now, listID: list.uuid?.uuidString, listName: list.name, rows: rows)
    }

    static func lists() -> [ListEntity] {
        open().lists().compactMap { list in
            list.uuid.map { ListEntity(id: $0.uuidString, name: list.name) }
        }
    }

    static func toggle(itemID: String) {
        let actions = open()
        guard let url = URL(string: itemID),
              let id = actions.context.persistentStoreCoordinator?.managedObjectID(forURIRepresentation: url),
              let item = try? actions.context.existingObject(with: id) as? ListItem
        else { return }
        actions.toggleDone(item)
    }
}

// MARK: Auswahl der Liste

nonisolated struct ListEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Liste"
    static let defaultQuery = ListQuery()

    /// UUID der Liste.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

nonisolated struct ListQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ListEntity] {
        await WidgetStore.lists().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ListEntity] {
        await WidgetStore.lists()
    }
}

/// Ohne Auswahl zeigt das Widget „Einkauf".
struct SelectListIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Liste wählen"
    static let description = IntentDescription("Welche Liste das Widget zeigt.")

    @Parameter(title: "Liste")
    var list: ListEntity?
}

// MARK: Abhaken

/// Hakt einen Artikel ab oder wieder auf. Danach zeichnet das System das Widget neu.
struct ToggleItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Artikel abhaken"
    static let isDiscoverable = false

    @Parameter(title: "Artikel")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        WidgetStore.toggle(itemID: itemID)
        return .result()
    }
}
