import AppKit
import RAMacCore
import SwiftUI

enum GameLibraryOrder: String, CaseIterable {
    case recent = "Most Recent"
    case launches = "Most Launched"
    case name = "Name"

    func precedes(_ lhs: ExperienceRecord, _ rhs: ExperienceRecord) -> Bool {
        switch self {
        case .name:
            let left = lhs.experienceName ?? "Place \(lhs.placeID)"
            let right = rhs.experienceName ?? "Place \(rhs.placeID)"
            let comparison = left.localizedStandardCompare(right)
            if comparison != .orderedSame { return comparison == .orderedAscending }
        case .launches:
            if lhs.launchCount != rhs.launchCount { return lhs.launchCount > rhs.launchCount }
        case .recent:
            break
        }
        if lhs.lastLaunchedAt != rhs.lastLaunchedAt { return lhs.lastLaunchedAt > rhs.lastLaunchedAt }
        return lhs.placeID < rhs.placeID
    }
}

struct GameLibraryView: View {
    private enum Entry: Hashable {
        case game(Int64)
        case privateServer(UUID)
    }

    @ObservedObject var store: AccountStore
    @Environment(\.openWindow) private var openWindow
    @State private var selection: Entry?
    @State private var reviewID: UUID?
    @State private var search = ""
    @AppStorage("libraryGameOrder") private var order = GameLibraryOrder.recent
    @State private var accountSearch = ""
    @State private var pendingRemoval: Set<Int64>?
    @State private var selectedAccounts = Set<UUID>()
    @State private var showsGameChooser = false
    @State private var showsPrivateServers = false

    var body: some View {
        libraryBrowser
            .alert("Remove \(pendingRemoval?.count ?? 0) from Recent Games?", isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ), presenting: pendingRemoval) { ids in
                Button("Remove", role: .destructive) {
                    if store.removeRecentGames(placeIDs: ids),
                       case .game(let id) = selection, !store.experiences.contains(where: { $0.placeID == id }) {
                        selection = nil
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Favorites, private servers and launch sets are kept.")
            }
            .sheet(isPresented: $showsGameChooser) {
                ExperienceChooserView(store: store) { game in
                    guard store.addGameToLibrary(game) else { return }
                    search = ""
                    selection = .game(game.placeID)
                    showsGameChooser = false
                }
            }
            .sheet(isPresented: $showsPrivateServers) {
                NavigationStack {
                    PrivateServerLibraryView(store: store) { server in
                        search = ""
                        selection = .privateServer(server.id)
                        showsPrivateServers = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showsPrivateServers = false }.keyboardShortcut(.cancelAction)
                        }
                    }
                }
                .adaptiveSheet(width: 680, height: 560)
            }
            .frame(minWidth: 760, minHeight: 520)
            .onChange(of: selection) { _ in
                clearReview()
            }
            .onChange(of: selectedAccounts) { _ in
                clearReview()
            }
            .onChange(of: store.accounts.map(\.id)) { ids in
                selectedAccounts.formIntersection(ids)
            }
            .robloxUpdateRecovery(store)
    }

    private var libraryBrowser: some View {
        NavigationSplitView {
            librarySidebar
        } detail: {
            libraryDetail
        }
        .toolbar {
            organizeMenu(filteredGames.filter { !$0.isFavorite })
            Button("Add Game", systemImage: "plus") { showsGameChooser = true }
                .help("Add Game")
                .labelStyle(WindowToolbarLabelStyle())
            Button("Manage Private Servers", systemImage: "lock") { showsPrivateServers = true }
                .help("Manage Private Servers")
                .labelStyle(WindowToolbarLabelStyle())
        }
    }

    private var librarySidebar: some View {
        let games = filteredGames
        let recentGames = games.filter { !$0.isFavorite }
        let servers = filteredServers
        return List(selection: $selection) {
            gameSection("Favorites", games: games.filter(\.isFavorite))
            gameSection("Recent Games", games: recentGames)
            if !servers.isEmpty {
                Section("Private Servers") {
                    ForEach(servers) { server in
                        Label(server.name, systemImage: "lock")
                            .tag(Entry.privateServer(server.id))
                    }
                }
            }
            if games.isEmpty && servers.isEmpty {
                Text(search.isEmpty ? "Add a game to start your library." : "No games or servers match.")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $search, placement: .sidebar, prompt: "Search games and servers")
        .navigationTitle("Game Library")
        .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 320)
    }

    private func organizeMenu(_ recentGames: [ExperienceRecord]) -> some View {
        Menu {
            Picker("Sort Games By", selection: $order) {
                ForEach(GameLibraryOrder.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            Divider()
            Button("Clear Shown Recents…", role: .destructive) {
                pendingRemoval = Set(recentGames.map(\.placeID))
            }
            .disabled(recentGames.isEmpty)
        } label: {
            Label("Organize", systemImage: "arrow.up.arrow.down")
        }
        .help("Organize games")
        .labelStyle(WindowToolbarLabelStyle())
    }

    @ViewBuilder
    private var libraryDetail: some View {
        if let destination {
            Form {
                Section {
                    LabeledContent("Place ID") {
                        Text(String(destination.placeID)).textSelection(.enabled)
                        Button("Copy Game Link", systemImage: "link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(
                                "https://www.roblox.com/games/\(destination.placeID)", forType: .string
                            )
                        }
                        .help("Copy the public game link without private server details")
                    }
                    if let game = store.experiences.first(where: { $0.placeID == destination.placeID }) {
                        LabeledContent("Launches", value: game.launchCount.formatted())
                        if game.launchCount > 0 {
                            LabeledContent("Last launched", value: game.lastLaunchedAt.formatted())
                        }
                    }
                }
                accountSection
                Section {
                    HStack {
                        Button("Running Accounts") { openWindow(id: "running-accounts") }
                        Spacer()
                        Button(store.isBatchLaunching ? "Starting…" : "Launch") {
                            let requestID = UUID()
                            reviewID = requestID
                            let accountIDs = eligibleIDs
                            Task {
                                await store.launchFromLibrary(
                                    accountIDs: accountIDs, placeID: destination.placeID,
                                    server: destination.server, requestID: requestID
                                )
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(eligibleIDs.isEmpty || store.isBusyWithRoblox)
                    }
                    if let reviewID {
                        BatchReadinessView(store: store, expectedID: reviewID)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(destination.name)
        } else {
            Text("Choose a game or private server.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var accountSection: some View {
        Section("Accounts") {
            let matches = store.accountsMatching(accountSearch)
            if !store.accounts.isEmpty {
                TextField("Filter by name, alias or group", text: $accountSearch)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Select Shown") {
                        selectedAccounts.formUnion(matches.map(\.id))
                        selectedAccounts.subtract(store.runningAccountIDs)
                    }
                    .disabled(!matches.contains(where: { !store.isRunning($0) }))
                    Button("Clear All") { selectedAccounts.removeAll() }
                        .disabled(eligibleIDs.isEmpty)
                    Spacer()
                    Text("\(eligibleIDs.count) selected").foregroundStyle(.secondary)
                }
                if matches.isEmpty { Text("No accounts match.").foregroundStyle(.secondary) }
            }
            if store.accounts.isEmpty {
                Button("Add Account") { openWindow(id: "add-account") }
            }
            if !store.groupNames.isEmpty {
                Menu("Select Group") {
                    ForEach(store.groupNames, id: \.self) { group in
                        Button(group) {
                            accountSearch = ""
                            selectedAccounts = Set(store.accounts.filter {
                                $0.belongs(to: group) && !store.isRunning($0)
                            }.map(\.id))
                        }
                    }
                }
            }
            ForEach(matches) { account in
                Toggle("\(account.title)  @\(account.username)", isOn: Binding(
                    get: { selectedAccounts.contains(account.id) && !store.isRunning(account) },
                    set: { if $0 { selectedAccounts.insert(account.id) } else { selectedAccounts.remove(account.id) } }
                ))
                .toggleStyle(.checkbox)
                .disabled(store.isRunning(account))
                .help(store.isRunning(account) ? "Roblox is already open for this account." : "")
            }
        }
    }

    private func clearReview() {
        store.invalidateLaunchRetries()
        if let reviewID { store.dismissBatchReview(expectedID: reviewID) }
        reviewID = nil
    }

    @ViewBuilder
    private func gameSection(_ title: String, games: [ExperienceRecord]) -> some View {
        if !games.isEmpty {
            Section(title) {
                ForEach(games) { game in
                    Label {
                        Text(game.experienceName ?? "Place \(game.placeID)")
                    } icon: {
                        if game.thumbnailURLString != nil {
                            ExperienceIcon(experience: game, size: 24)
                        } else {
                            Image(systemName: "gamecontroller")
                        }
                    }
                    .tag(Entry.game(game.placeID))
                    .contextMenu {
                        Button(game.isFavorite ? "Remove Favorite" : "Add Favorite") {
                            store.setExperienceFavorite(game, isFavorite: !game.isFavorite)
                        }
                        if !game.isFavorite {
                            Button("Remove from Recents…", role: .destructive) {
                                pendingRemoval = [game.placeID]
                            }
                        }
                    }
                }
            }
        }
    }

    private var filteredGames: [ExperienceRecord] {
        store.experiences.filter {
            matches($0.experienceName ?? "") || matches(String($0.placeID))
        }.sorted(by: order.precedes)
    }

    private var filteredServers: [SavedPrivateServer] {
        store.privateServers.filter { matches($0.name) || matches(String($0.placeID)) }
    }

    private func matches(_ name: String) -> Bool {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || name.localizedCaseInsensitiveContains(term)
    }

    private var eligibleIDs: Set<UUID> {
        selectedAccounts.intersection(store.accounts.map(\.id)).subtracting(store.runningAccountIDs)
    }

    private var destination: (name: String, placeID: Int64, server: RobloxServerSelection)? {
        switch selection {
        case .game(let placeID):
            guard let game = store.experiences.first(where: { $0.placeID == placeID }) else { return nil }
            return (game.experienceName ?? "Place \(placeID)", placeID, .automatic)
        case .privateServer(let id):
            guard let server = store.privateServers.first(where: { $0.id == id }) else { return nil }
            return (server.name, server.placeID, .privateLink(server.link))
        case nil:
            return nil
        }
    }
}
