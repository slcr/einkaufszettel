import Combine
import CoreData
import SwiftUI

/// Rahmen der App: wählt die Liste (iOS über das Titelmenü, macOS über die Seitenleiste)
/// und verwaltet Listen (anlegen, umbenennen, teilen, löschen).
struct RootView: View {
    let persistence: Persistence

    @Environment(\.managedObjectContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    /// `nil` im Speicherbetrieb (Tests, Demo): dann gibt es kein Teilen.
    @Environment(ListSharing.self) private var sharing: ListSharing?
    /// Ebenso `nil` im Speicherbetrieb.
    @Environment(HomeAssistantSync.self) private var homeAssistant: HomeAssistantSync?
    /// `nil` in Tests: sie sollen nicht ins Netz.
    @Environment(OfferStore.self) private var offers: OfferStore?
    @FetchRequest(sortDescriptors: [SortDescriptor(\ShoppingList.sortIndex), SortDescriptor(\ShoppingList.createdAt)])
    private var lists: FetchedResults<ShoppingList>
    /// Pro Gerät gemerkt, nicht geteilt.
    @AppStorage(OpenListIntent.selectionKey) private var selectedID = ""

    @State private var isCreating = false
    @State private var renaming: ShoppingList?
    @State private var deleting: ShoppingList?
    @State private var nameDraft = ""
    /// Erst nach dem ersten Abgleich steht fest, ob es schon Listen gibt.
    @State private var isReady = false
    @State private var showsHomeAssistant = false
    @State private var showsIconCandidates = false
    @State private var showsOffers = false

    private var actions: ShoppingActions { ShoppingActions(context: context) }

    private var current: ShoppingList? {
        lists.first { $0.uuid?.uuidString == selectedID } ?? lists.first
    }

    var body: some View {
        content
            .task {
                if lists.isEmpty { await persistence.waitForFirstImport() }
                if lists.isEmpty { select(actions.ensureDefaultList()) }
                isReady = true
            }
            .task {
                await homeAssistant?.run()
            }
            .task {
                await offers?.refreshIfNeeded()
            }
            .onReceive(remoteChanges) { _ in
                actions.removeEmptyDuplicateDefaultLists { sharing?.isShared($0) ?? false }
                actions.mergeDuplicateItems()
            }
            #if os(iOS)
            .sheet(isPresented: $showsHomeAssistant) {
                if let homeAssistant {
                    NavigationStack {
                        HomeAssistantSettings()
                            .navigationTitle("Home Assistant")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Fertig") { showsHomeAssistant = false }
                                }
                            }
                    }
                    .environment(homeAssistant)
                }
            }
            #endif
            .sheet(isPresented: $showsOffers) {
                // Was man dort antippt, landet auf der gerade offenen Liste.
                if let current {
                    OffersScreen(list: current)
                        .environment(\.managedObjectContext, context)
                        .environment(offers)
                }
            }
            .sheet(isPresented: $showsIconCandidates) {
                IconCandidatesView()
                    .environment(\.managedObjectContext, context)
            }
            .onChange(of: scenePhase) {
                // Solange die App im Hintergrund schlief, kann das Widget abgehakt haben.
                guard scenePhase == .active else { return }
                persistence.mergeWidgetChanges()
                // Über Nacht im Hintergrund: am Morgen gelten neue Angebote.
                Task { await offers?.refreshIfNeeded() }
            }
            .onOpenURL { url in
                // Ein Tipp neben die Zeilen des Widgets öffnet dessen Liste: einkaufszettel://liste/<UUID>
                if url.host() == "liste" { selectedID = url.lastPathComponent }
            }
            .overlay {
                if let activity = sharing?.activity {
                    ProgressView(activity)
                        .padding(20)
                        .background(.regularMaterial, in: .rect(cornerRadius: 16))
                        .transition(.opacity)
                }
            }
            .animation(.default, value: sharing?.activity)
            .alert("Hinweis", isPresented: Binding(
                get: { sharing?.errorMessage != nil },
                set: { if !$0 { sharing?.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(sharing?.errorMessage ?? "")
            }
            .alert("Neue Liste", isPresented: $isCreating) {
                TextField("Name", text: $nameDraft)
                Button("Abbrechen", role: .cancel) {}
                Button("Anlegen") {
                    guard !nameDraft.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    select(actions.createList(named: nameDraft))
                }
            }
            .alert("Liste umbenennen", isPresented: isPresented($renaming)) {
                TextField("Name", text: $nameDraft)
                Button("Abbrechen", role: .cancel) {}
                Button("Sichern") {
                    if let renaming { actions.rename(renaming, to: nameDraft) }
                }
            }
            .confirmationDialog(
                "„\(deleting?.name ?? "")“ mit allen Artikeln löschen?",
                isPresented: isPresented($deleting),
                titleVisibility: .visible
            ) {
                Button("Liste löschen", role: .destructive) {
                    if let deleting { actions.delete(deleting) }
                }
            }
    }

    /// Änderungen aus iCloud, gebündelt: nach einem Abgleich kommen viele Meldungen kurz hintereinander.
    private var remoteChanges: some Publisher<Notification, Never> {
        NotificationCenter.default
            .publisher(for: .NSPersistentStoreRemoteChange, object: persistence.container.persistentStoreCoordinator)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
    }

    @ViewBuilder
    private var content: some View {
        if lists.isEmpty, !isReady {
            ProgressView("Listen werden geladen …")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
        } else {
            navigation
        }
    }

    @ViewBuilder
    private var navigation: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: Binding(get: { current?.uuid?.uuidString }, set: { selectedID = $0 ?? "" })) {
                ForEach(lists) { list in
                    Label(list.name, systemImage: isShared(list) ? "person.2" : "list.bullet")
                        // Nicht optional: die Auswahl ist `String?`, ein Tag vom Typ `String?` passt nie dazu.
                        .tag(list.uuid?.uuidString ?? "")
                        .contextMenu { manageButtons(for: list) }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 200)
            .safeAreaInset(edge: .bottom, alignment: .leading) {
                HStack {
                    Button("Neue Liste", systemImage: "plus", action: startCreating)
                    Spacer()
                    if offers != nil {
                        Button("Angebote", systemImage: "tag") { showsOffers = true }
                            .labelStyle(.iconOnly)
                            .help("Angebote")
                            .keyboardShortcut("a", modifiers: [.command, .shift])
                    }
                    Button("Icon-Kandidaten", systemImage: "photo.badge.plus") { showsIconCandidates = true }
                        .labelStyle(.iconOnly)
                        .help("Icon-Kandidaten")
                }
                .buttonStyle(.borderless)
                .padding(12)
            }
        } detail: {
            if let current {
                ListScreen(list: current).id(current.objectID)
            }
        }
        #else
        NavigationStack {
            if let current {
                ListScreen(list: current)
                    .id(current.objectID)
                    .toolbarTitleMenu {
                        if offers != nil {
                            Button("Angebote", systemImage: "tag") { showsOffers = true }
                            Divider()
                        }
                        Picker("Liste", selection: Binding(get: { current.uuid?.uuidString ?? "" }, set: { selectedID = $0 })) {
                            ForEach(lists) { list in
                                if isShared(list) {
                                    Label(list.name, systemImage: "person.2").tag(list.uuid?.uuidString ?? "")
                                } else {
                                    Text(list.name).tag(list.uuid?.uuidString ?? "")
                                }
                            }
                        }
                        Divider()
                        Button("Neue Liste", systemImage: "plus", action: startCreating)
                        manageButtons(for: current)
                        Divider()
                        if homeAssistant != nil {
                            Button("Home Assistant", systemImage: "house") { showsHomeAssistant = true }
                        }
                        Button("Icon-Kandidaten", systemImage: "photo.badge.plus") { showsIconCandidates = true }
                    }
            }
        }
        #endif
    }

    @ViewBuilder
    private func manageButtons(for list: ShoppingList) -> some View {
        Button("Umbenennen", systemImage: "pencil") {
            nameDraft = list.name
            renaming = list
        }
        if let sharing {
            // Für Eingeladene führt derselbe Dialog zum Verlassen der Liste.
            Button(sharing.isParticipant(list) ? "Geteilte Liste" : "Teilen", systemImage: "person.crop.circle.badge.plus") {
                Task { await sharing.present(for: list) }
            }
        }
        // Löschen kann nur, wem die Liste gehört.
        if !(sharing?.isParticipant(list) ?? false) {
            Button("Liste löschen", systemImage: "trash", role: .destructive) {
                deleting = list
            }
            // Eine Liste muss bleiben, sonst hat die App nichts anzuzeigen.
            .disabled(lists.count < 2)
        }
    }

    private func isShared(_ list: ShoppingList) -> Bool {
        guard let sharing else { return false }
        // `revision` lesen, damit die Ansicht nach Teilen oder Annehmen neu rechnet.
        _ = sharing.revision
        return sharing.isShared(list)
    }

    private func startCreating() {
        nameDraft = ""
        isCreating = true
    }

    private func select(_ list: ShoppingList) {
        selectedID = list.uuid?.uuidString ?? ""
    }

    private func isPresented<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}
