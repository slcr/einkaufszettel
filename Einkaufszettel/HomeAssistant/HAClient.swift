import Foundation

/// Was beide Seiten von einem Artikel wissen. Daran misst der Abgleich, wer etwas geändert hat.
nonisolated struct HAState: Equatable, Sendable {
    /// Der Artikelname; in Home Assistant der Titel des Eintrags.
    var summary: String
    /// Anzahl und Notiz, z. B. „3× · Bio". Leer bei einem Stück ohne Notiz.
    var description: String
    var isDone: Bool

    init(summary: String, description: String = "", isDone: Bool = false) {
        self.summary = summary
        self.description = description
        self.isDone = isDone
    }

    init(_ item: ListItem) {
        self.init(summary: item.name,
                  description: Self.describe(quantity: Int(item.quantity), note: item.note),
                  isDone: item.isDone)
    }

    static func describe(quantity: Int, note: String) -> String {
        let count = quantity > 1 ? "\(quantity)×" : ""
        return [count, note].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Umkehrung von `describe`. Was nicht mit einer Anzahl beginnt, ist ganz Notiz.
    static func parse(description: String) -> (quantity: Int, note: String) {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = text.wholeMatch(of: /(\d{1,2})\s*[×x](?:\s*·\s*(.*))?/),
              let quantity = Int(match.1), quantity >= 1
        else { return (1, text) }
        return (quantity, String(match.2 ?? ""))
    }

    // Als Text am Artikel gespeichert (`ListItem.haSynced`).
    private static let separator = "\u{1F}"

    var encoded: String {
        [summary, description, isDone ? "1" : "0"].joined(separator: Self.separator)
    }

    init?(encoded: String?) {
        guard let parts = encoded?.components(separatedBy: Self.separator), parts.count == 3 else { return nil }
        self.init(summary: parts[0], description: parts[1], isDone: parts[2] == "1")
    }
}

/// Ein Eintrag einer To-do-Liste in Home Assistant.
nonisolated struct HAItem: Equatable, Sendable {
    var uid: String
    var state: HAState
}

/// Eine To-do-Liste in Home Assistant, zur Auswahl in den Einstellungen.
nonisolated struct HAList: Identifiable, Hashable, Sendable {
    /// Die Entität, z. B. `todo.einkauf`.
    let id: String
    let name: String
}

/// Adressen und Token. Liegen pro Gerät im Schlüsselbund, siehe `HAKeychain`.
nonisolated struct HAConnection: Codable, Equatable, Sendable {
    /// Adresse im Heimnetz, z. B. `http://homeassistant.local:8123`. Darf leer sein.
    var internalURL = ""
    /// Adresse von unterwegs.
    var externalURL = ""
    /// Langlebiges Zugriffstoken aus dem Profil in Home Assistant.
    var token = ""

    /// Die Adresse im Heimnetz zuerst: sie antwortet zu Hause schneller und braucht kein Internet.
    var baseURLs: [URL] {
        [internalURL, externalURL].compactMap(Self.url)
    }

    var isUsable: Bool {
        !baseURLs.isEmpty && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func url(_ text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") { trimmed = "https://" + trimmed }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let url = URL(string: trimmed), url.host() != nil else { return nil }
        return url
    }
}

nonisolated enum HAError: Error, Equatable {
    /// Keine der Adressen antwortet: unterwegs ohne Adresse für unterwegs, oder Home Assistant ist aus.
    case unreachable
    /// Das Token wird nicht angenommen.
    case unauthorized
    /// Home Assistant hat die Anfrage abgelehnt (HTTP-Status), etwa weil es die Liste nicht mehr gibt.
    case rejected(Int)
    case malformedResponse
}

/// Die Aufrufe der REST-Schnittstelle von Home Assistant, die der Abgleich braucht.
final class HAClient {
    typealias Transport = @MainActor (URLRequest) async throws -> (Data, URLResponse)

    private let connection: HAConnection
    private let transport: Transport
    /// Die Adresse, die zuletzt geantwortet hat. Sie kommt beim nächsten Aufruf zuerst dran.
    private var preferred: URL?

    init(connection: HAConnection, transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }) {
        self.connection = connection
        self.transport = transport
    }

    /// Alle To-do-Listen, nach Namen sortiert.
    func lists() async throws -> [HAList] {
        struct State: Decodable {
            struct Attributes: Decodable {
                let friendlyName: String?
                enum CodingKeys: String, CodingKey { case friendlyName = "friendly_name" }
            }
            let entityID: String
            let attributes: Attributes?
            enum CodingKeys: String, CodingKey { case entityID = "entity_id", attributes }
        }
        let states = try decode([State].self, from: try await send("GET", "/api/states"))
        return states
            .filter { $0.entityID.hasPrefix("todo.") }
            .map { HAList(id: $0.entityID, name: $0.attributes?.friendlyName ?? $0.entityID) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Offene und erledigte Einträge einer Liste.
    func items(in entityID: String) async throws -> [HAItem] {
        struct Response: Decodable {
            struct Entry: Decodable { let items: [Item] }
            struct Item: Decodable {
                let uid: String?
                let summary: String?
                let status: String?
                let description: String?
            }
            let lists: [String: Entry]
            enum CodingKeys: String, CodingKey { case lists = "service_response" }
        }
        // Ohne `status` liefert Home Assistant nur Offenes.
        let data = try await send("POST", "/api/services/todo/get_items?return_response",
                                  body: ["entity_id": entityID, "status": ["needs_action", "completed"]])
        guard let entry = try decode(Response.self, from: data).lists[entityID] else { throw HAError.malformedResponse }
        return entry.items.compactMap { item in
            // Ohne UID lässt sich ein Eintrag nicht wiederfinden.
            guard let uid = item.uid else { return nil }
            return HAItem(uid: uid, state: HAState(summary: item.summary ?? "", description: item.description ?? "",
                                                   isDone: item.status == "completed"))
        }
    }

    /// Legt einen offenen Eintrag an. Seine UID vergibt Home Assistant; sie steht erst im nächsten `items`.
    func add(_ state: HAState, to entityID: String) async throws {
        var body: [String: Any] = ["entity_id": entityID, "item": state.summary]
        if !state.description.isEmpty { body["description"] = state.description }
        _ = try await send("POST", "/api/services/todo/add_item", body: body)
    }

    /// Ändert nur, was sich unterscheidet: Listen ohne Beschreibung lehnen das Feld sonst ab.
    func update(uid: String, from old: HAState, to new: HAState, in entityID: String) async throws {
        var body: [String: Any] = ["entity_id": entityID, "item": uid]
        if new.summary != old.summary { body["rename"] = new.summary }
        if new.isDone != old.isDone { body["status"] = new.isDone ? "completed" : "needs_action" }
        if new.description != old.description { body["description"] = new.description }
        guard body.count > 2 else { return }
        _ = try await send("POST", "/api/services/todo/update_item", body: body)
    }

    func remove(uid: String, from entityID: String) async throws {
        _ = try await send("POST", "/api/services/todo/remove_item", body: ["entity_id": entityID, "item": uid])
    }

    // MARK: Intern

    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw HAError.malformedResponse
        }
    }

    /// Versucht die Adressen der Reihe nach. Antwortet eine nicht, ist das kein Fehler, solange eine andere es tut.
    private func send(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Data {
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let all = connection.baseURLs
        let bases = all.filter { $0 == preferred } + all.filter { $0 != preferred }
        for base in bases {
            guard let url = URL(string: base.absoluteString + path) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 6)
            request.httpMethod = method
            request.setValue("Bearer \(connection.token.trimmingCharacters(in: .whitespacesAndNewlines))",
                             forHTTPHeaderField: "Authorization")
            if let payload {
                request.httpBody = payload
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await transport(request)
            } catch {
                try Task.checkCancellation()
                continue
            }
            guard let http = response as? HTTPURLResponse else { throw HAError.malformedResponse }
            preferred = base
            switch http.statusCode {
            case 200..<300: return data
            case 401, 403: throw HAError.unauthorized
            default: throw HAError.rejected(http.statusCode)
            }
        }
        throw HAError.unreachable
    }
}

/// Die Verbindung im Schlüsselbund dieses Geräts (nicht in iCloud).
nonisolated enum HAKeychain {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "de.chrisjahn.einkaufszettel.home-assistant",
            kSecAttrAccount as String: "verbindung",
        ]
    }

    static func load() -> HAConnection? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(HAConnection.self, from: data)
    }

    /// `nil` löscht die Verbindung.
    static func save(_ connection: HAConnection?) {
        SecItemDelete(query as CFDictionary)
        guard let connection, let data = try? JSONEncoder().encode(connection) else { return }
        var item = query
        item[kSecValueData as String] = data
        SecItemAdd(item as CFDictionary, nil)
    }
}
