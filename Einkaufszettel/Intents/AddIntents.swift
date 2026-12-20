import AppIntents
import CoreData

/// Ein Katalog-Artikel als Wert für Siri und Kurzbefehle. Die Namen und Aliasse aller Artikel sind
/// Siri bekannt, deshalb geht „Milch auf den Einkaufszettel" in einem Satz.
nonisolated struct ArticleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Artikel"
    static let defaultQuery = ArticleQuery()

    /// Katalog-ID.
    let id: String
    let name: String
    let aliases: [String]

    init(_ item: CatalogItem) {
        id = item.id
        name = item.name
        aliases = item.aliases
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", synonyms: aliases.map { "\($0)" })
    }
}

nonisolated struct ArticleQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ArticleEntity] {
        identifiers.compactMap { Catalog.bundled.item(id: $0) }.map(ArticleEntity.init)
    }

    func entities(matching string: String) async throws -> [ArticleEntity] {
        let query = Catalog.normalize(string)
        return Catalog.bundled.items
            .compactMap { item in Catalog.bundled.matchQuality(of: item.id, normalizedQuery: query).map { ($0, item) } }
            .sorted { $0.0 < $1.0 }
            .map { ArticleEntity($0.1) }
    }

    func suggestedEntities() async throws -> [ArticleEntity] {
        Catalog.bundled.items.map(ArticleEntity.init)
    }
}

/// „Hey Siri, Milch auf den Einkaufszettel." Immer Anzahl 1; steht der Artikel schon offen auf der
/// Liste, wird es einer mehr.
struct AddArticleIntent: AppIntent {
    static let title: LocalizedStringResource = "Artikel auf den Einkaufszettel"
    static let description = IntentDescription("Setzt einen Artikel auf die Liste, auf der er am häufigsten steht.")

    @Parameter(title: "Artikel", requestValueDialog: "Was soll auf den Zettel?")
    var article: ArticleEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: VoiceAdd.add(article.name)))
    }
}

/// Für alles, was nicht im Katalog steht: Siri fragt nach, was auf den Zettel soll.
struct AddFreeTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Etwas auf den Einkaufszettel"
    static let description = IntentDescription("Fragt, was auf den Zettel soll, und setzt es auf die Liste.")

    @Parameter(title: "Artikel", requestValueDialog: "Was soll auf den Zettel?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: VoiceAdd.add(text)))
    }
}

/// Das Hinzufügen per Sprache, einmal für beide Wege.
enum VoiceAdd {
    /// Setzt den Artikel auf seine Liste und liefert den Satz, den Siri antwortet.
    static func add(_ text: String, using actions: ShoppingActions? = nil) -> String {
        let actions = actions ?? ShoppingActions(context: Persistence.active.viewContext)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Das habe ich nicht verstanden." }
        let list = actions.listForVoice(trimmed)
        let item = actions.add(actions.entry(for: trimmed, in: list), to: list)
        let place = list.name == ShoppingActions.defaultListName ? "auf dem Einkaufszettel" : "auf der Liste \(list.name)"
        return item.quantity > 1 ? "\(item.name) steht jetzt \(item.quantity)-mal \(place)." : "\(item.name) steht \(place)."
    }
}

struct EinkaufszettelShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddArticleIntent(),
            phrases: [
                "\(\.$article) auf den \(.applicationName)",
                "Setze \(\.$article) auf den \(.applicationName)",
            ],
            shortTitle: "Artikel hinzufügen",
            systemImageName: "cart.badge.plus"
        )
        AppShortcut(
            intent: AddFreeTextIntent(),
            phrases: [
                "Etwas auf den \(.applicationName)",
                "Neuer Artikel auf den \(.applicationName)",
            ],
            shortTitle: "Etwas hinzufügen",
            systemImageName: "plus"
        )
    }
}
