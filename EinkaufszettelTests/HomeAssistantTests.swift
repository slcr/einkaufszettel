import CoreData
import Foundation
import Testing
@testable import Einkaufszettel

/// Ein Home Assistant mit einer To-do-Liste, so weit der Abgleich ihn braucht.
final class FakeHA {
    static let entity = "todo.einkauf"

    var items: [HAItem] = []
    /// Schreibende Aufrufe in der Reihenfolge ihres Eintreffens.
    var writes: [String] = []
    /// Hosts, die nicht antworten.
    var deadHosts: Set<String> = []
    var status = 200
    private var counter = 0

    func add(_ summary: String, description: String = "", isDone: Bool = false) {
        counter += 1
        items.append(HAItem(uid: "uid-\(counter)", state: HAState(summary: summary, description: description, isDone: isDone)))
    }

    func edit(_ summary: String, _ change: (inout HAState) -> Void) {
        guard let index = items.firstIndex(where: { $0.state.summary == summary }) else { return }
        change(&items[index].state)
    }

    func state(_ summary: String) -> HAState? {
        items.first { $0.state.summary == summary }?.state
    }

    func handle(_ request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url, !deadHosts.contains(url.host() ?? "") else { throw URLError(.cannotConnectToHost) }
        guard status == 200 else { return try respond(url, status: status) }
        let body = (request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        switch url.path() {
        case "/api/states":
            return try respond(url, json: [
                ["entity_id": "light.kueche", "state": "on", "attributes": ["friendly_name": "Küche", "brightness": 200]],
                ["entity_id": Self.entity, "state": "\(items.count)", "attributes": ["friendly_name": "Einkauf"]],
            ])
        case "/api/services/todo/get_items":
            // Ohne `return_response` lehnt Home Assistant den Aufruf ab.
            guard url.query() == "return_response" else { return try respond(url, status: 400) }
            let wanted = body["status"] as? [String] ?? ["needs_action"]
            let listed = items.filter { wanted.contains($0.state.isDone ? "completed" : "needs_action") }.map { item in
                var entry = ["uid": item.uid, "summary": item.state.summary,
                             "status": item.state.isDone ? "completed" : "needs_action"]
                if !item.state.description.isEmpty { entry["description"] = item.state.description }
                return entry
            }
            return try respond(url, json: ["changed_states": [Any](), "service_response": [Self.entity: ["items": listed]]])
        case "/api/services/todo/add_item":
            guard url.query() == nil, let summary = body["item"] as? String else { return try respond(url, status: 400) }
            add(summary, description: body["description"] as? String ?? "")
            writes.append("add \(summary)")
        case "/api/services/todo/update_item":
            guard let index = items.firstIndex(where: { $0.uid == body["item"] as? String }) else { return try respond(url, status: 400) }
            if let name = body["rename"] as? String { items[index].state.summary = name }
            if let status = body["status"] as? String { items[index].state.isDone = status == "completed" }
            if let description = body["description"] as? String { items[index].state.description = description }
            writes.append("update \(items[index].state.summary)")
        case "/api/services/todo/remove_item":
            guard let index = items.firstIndex(where: { $0.uid == body["item"] as? String }) else { return try respond(url, status: 400) }
            writes.append("remove \(items.remove(at: index).state.summary)")
        default:
            return try respond(url, status: 404)
        }
        return try respond(url, json: [Any]())
    }

    private func respond(_ url: URL, status: Int = 200, json: Any = [Any]()) throws -> (Data, URLResponse) {
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (try JSONSerialization.data(withJSONObject: json), response)
    }
}

struct HomeAssistantTests {
    let persistence = Persistence(.inMemory)
    let home = FakeHA()
    let actions: ShoppingActions
    let list: ShoppingList
    let client: HAClient

    init() {
        actions = ShoppingActions(context: persistence.viewContext)
        list = actions.createList(named: "Einkauf")
        actions.connect(list, toHomeAssistantList: FakeHA.entity)
        let home = home
        client = HAClient(connection: HAConnection(externalURL: "https://ha.example", token: "geheim")) {
            try await home.handle($0)
        }
    }

    private func sync() async throws {
        try await HAListSync(actions: actions, client: client).run(list)
    }

    @discardableResult
    private func add(_ text: String, quantity: Int = 1) -> ListItem {
        actions.add(actions.entry(for: text, in: list), to: list, quantity: quantity)
    }

    private func item(_ key: String) -> ListItem? {
        actions.item(for: key, in: list)
    }

    @Test func `the first sync brings both sides together`() async throws {
        add("Milch", quantity: 2)
        add("Brot")
        home.add("Milch")
        home.add("drei Eier")
        home.add("Butter", isDone: true)
        try await sync()
        #expect(item("milch")?.quantity == 2)
        #expect(item("eier")?.quantity == 3)
        // Was in Home Assistant schon erledigt ist, kommt nicht auf die Liste.
        #expect(item("butter") == nil)
        #expect(home.state("Milch") == HAState(summary: "Milch", description: "2×"))
        #expect(home.state("Eier") == HAState(summary: "Eier", description: "3×"))
        #expect(home.state("Brot") == HAState(summary: "Brot"))
        #expect(home.items.count == 4)
    }

    @Test func `a sync without changes writes nothing, neither there nor here`() async throws {
        add("Milch", quantity: 2)
        home.add("drei Eier")
        try await sync()
        home.writes = []
        final class Counter: @unchecked Sendable { var saves = 0 }
        let counter = Counter()
        let observer = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextDidSave, object: persistence.viewContext, queue: nil
        ) { _ in counter.saves += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        try await sync()
        #expect(home.writes.isEmpty)
        #expect(counter.saves == 0)
    }

    @Test func `checking off travels in both directions`() async throws {
        let milk = add("Milch")
        try await sync()
        actions.toggleDone(milk)
        try await sync()
        #expect(home.state("Milch")?.isDone == true)
        home.edit("Milch") { $0.isDone = false }
        try await sync()
        #expect(!milk.isDone)
    }

    @Test func `deleting travels in both directions`() async throws {
        let milk = add("Milch")
        add("Brot")
        add("Eier")
        try await sync()
        actions.delete(milk)
        try await sync()
        #expect(home.state("Milch") == nil)
        home.items.removeAll { $0.state.summary == "Brot" }
        try await sync()
        #expect(item("brot") == nil)
        #expect(item("eier") != nil)
        #expect(home.items.map(\.state.summary) == ["Eier"])
    }

    @Test func `an edit in Home Assistant reaches the app`() async throws {
        let milk = add("Milch")
        try await sync()
        home.edit("Milch") { $0.description = "4× · laktosefrei" }
        try await sync()
        #expect(milk.quantity == 4)
        #expect(milk.note == "laktosefrei")
    }

    @Test func `the app wins when both sides changed`() async throws {
        let milk = add("Milch")
        try await sync()
        actions.update(milk, name: "Milch", quantity: 2, note: "Bio", categoryID: milk.categoryID)
        home.edit("Milch") { $0.description = "5×" }
        try await sync()
        #expect(milk.quantity == 2)
        #expect(home.state("Milch")?.description == "2× · Bio")
    }

    @Test func `a spoken article that is already on the list counts up and leaves one entry`() async throws {
        let milk = add("Milch")
        try await sync()
        home.add("zwei Milch")
        try await sync()
        #expect(milk.quantity == 3)
        #expect(home.items.map(\.state) == [HAState(summary: "Milch", description: "3×")])
    }

    @Test func `an unknown spoken article becomes free text`() async throws {
        home.add("dübel")
        try await sync()
        let item = try #require(list.items?.first)
        #expect(item.name == "Dübel")
        #expect(item.catalogID == nil)
        #expect(home.state("Dübel") != nil)
    }

    @Test func `a list emptied in Home Assistant does not empty the app`() async throws {
        add("Milch")
        add("Brot")
        add("Eier")
        try await sync()
        home.items = []
        try await sync()
        #expect(list.items?.count == 3)
        #expect(home.items.count == 3)
    }

    @Test func `clearing completed entries in Home Assistant tidies up the app`() async throws {
        let milk = add("Milch")
        let bread = add("Brot")
        try await sync()
        actions.toggleDone(milk)
        actions.toggleDone(bread)
        try await sync()
        home.items.removeAll(where: \.state.isDone)
        try await sync()
        #expect(list.items?.isEmpty == true)
        #expect(home.items.isEmpty)
    }

    @Test func `connecting to another list forgets the links`() async throws {
        let milk = add("Milch")
        try await sync()
        #expect(milk.haUID != nil)
        actions.connect(list, toHomeAssistantList: "todo.andere")
        #expect(milk.haUID == nil)
        #expect(milk.haSynced == nil)
        #expect(list.haKnownUIDs == nil)
    }

    @Test func `the same article twice on a list is merged`() {
        let first = add("Milch")
        let twin = ListItem(context: persistence.viewContext)
        twin.key = "milch"
        twin.name = "Milch"
        twin.quantity = 3
        twin.addedAt = .distantFuture
        twin.list = list
        #expect(actions.mergeDuplicateItems() == 1)
        #expect(list.items == [first])
        #expect(first.quantity == 3)
    }

    @Test func `the client uses the second address and tells a bad token from no answer`() async throws {
        let home = home
        let client = HAClient(connection: HAConnection(internalURL: "http://ha.local:8123", externalURL: "ha.example", token: "geheim")) {
            try await home.handle($0)
        }
        home.deadHosts = ["ha.local"]
        #expect(try await client.lists() == [HAList(id: FakeHA.entity, name: "Einkauf")])
        home.deadHosts = ["ha.local", "ha.example"]
        await #expect(throws: HAError.unreachable) { try await client.lists() }
        home.deadHosts = []
        home.status = 401
        await #expect(throws: HAError.unauthorized) { try await client.lists() }
    }

    @Test(arguments: [(1, "", ""), (3, "", "3×"), (2, "Bio", "2× · Bio"), (1, "Bio", "Bio")])
    func `quantity and note round-trip through the description`(quantity: Int, note: String, description: String) {
        #expect(HAState.describe(quantity: quantity, note: note) == description)
        #expect(HAState.parse(description: description) == (quantity, note))
    }
}
