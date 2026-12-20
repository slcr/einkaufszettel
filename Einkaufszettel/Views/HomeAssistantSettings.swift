import CoreData
import SwiftUI

/// Verbindung zu Home Assistant und die Zuordnung „Liste ↔ To-do-Liste".
struct HomeAssistantSettings: View {
    @Environment(HomeAssistantSync.self) private var sync
    @Environment(\.managedObjectContext) private var context
    @FetchRequest(sortDescriptors: [SortDescriptor(\ShoppingList.sortIndex), SortDescriptor(\ShoppingList.createdAt)])
    private var lists: FetchedResults<ShoppingList>

    @State private var draft = HAConnection()
    @State private var remoteLists: [HAList] = []
    @State private var isConnecting = false
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                // Auf dem iPhone zeigt ein Formular die Feldnamen sonst nur als Platzhalter.
                LabeledContent("Adresse") {
                    TextField("Adresse", text: $draft.externalURL, prompt: Text(verbatim: "https://…")).labelsHidden().multilineTextAlignment(.trailing)
                }
                LabeledContent("Im Heimnetz") {
                    TextField("Im Heimnetz", text: $draft.internalURL, prompt: Text("optional")).labelsHidden().multilineTextAlignment(.trailing)
                }
                LabeledContent("Token") {
                    SecureField("Token", text: $draft.token, prompt: Text("einfügen")).labelsHidden().multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Verbindung")
            } footer: {
                Text("Das Token legst du in Home Assistant in deinem Profil unter „Sicherheit“ als langlebiges Zugriffstoken an. Adresse und Token bleiben auf diesem Gerät.")
            }
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
            #endif
            .autocorrectionDisabled()

            Section {
                Button(isConnecting ? "Verbinde …" : "Verbinden", action: connect)
                    .disabled(!draft.isUsable || isConnecting)
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                } else if let statusText {
                    Text(statusText)
                        .foregroundStyle(.secondary)
                }
            }

            if !remoteLists.isEmpty {
                Section {
                    ForEach(lists) { list in
                        Picker(list.name, selection: mapping(for: list)) {
                            Text("Kein Abgleich").tag(String?.none)
                            ForEach(options(for: list)) { remote in
                                Text(remote.name).tag(String?.some(remote.id))
                            }
                        }
                    }
                } header: {
                    Text("Listen")
                } footer: {
                    Text("Abgeglichen wird, solange die App offen ist. Was du Home Assistant ansagst, landet auf der Liste; Anzahl und Notiz stehen dort in der Beschreibung. Widersprechen sich beide Seiten, gilt die App.")
                }
            }

            if sync.connection.isUsable {
                Section {
                    Button("Verbindung trennen", role: .destructive) {
                        sync.disconnect()
                        draft = HAConnection()
                        remoteLists = []
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task {
            draft = sync.connection
            if draft.isUsable { remoteLists = (try? await sync.lists()) ?? [] }
        }
    }

    private var statusText: String? {
        switch sync.status {
        case .notConnected: nil
        case .waiting: "Verbunden."
        case .synced(let date): "Zuletzt abgeglichen um \(date.formatted(date: .omitted, time: .shortened))."
        case .unreachable: "Home Assistant ist gerade nicht erreichbar."
        case .unauthorized: "Das Token wird nicht mehr angenommen."
        case .failed: "Der letzte Abgleich ist gescheitert."
        }
    }

    /// Die Listen aus Home Assistant; dazu die bisherige Zuordnung, falls es sie dort nicht mehr gibt.
    private func options(for list: ShoppingList) -> [HAList] {
        guard let current = list.haEntityID, !remoteLists.contains(where: { $0.id == current }) else { return remoteLists }
        return remoteLists + [HAList(id: current, name: current)]
    }

    private func mapping(for list: ShoppingList) -> Binding<String?> {
        Binding {
            list.haEntityID
        } set: { entityID in
            ShoppingActions(context: context).connect(list, toHomeAssistantList: entityID)
        }
    }

    private func connect() {
        isConnecting = true
        problem = nil
        Task {
            defer { isConnecting = false }
            do {
                remoteLists = try await sync.connect(draft)
                if remoteLists.isEmpty { problem = "Verbunden, aber Home Assistant hat keine To-do-Liste. Lege dort eine an („Lokale To-do-Liste“)." }
            } catch HAError.unauthorized {
                problem = "Das Token wird nicht angenommen."
            } catch HAError.unreachable {
                problem = "Unter dieser Adresse antwortet kein Home Assistant."
            } catch {
                problem = "Die Antwort war nicht die eines Home Assistant."
            }
        }
    }
}
