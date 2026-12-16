import RAMacCore
import SwiftUI

struct AccountLaunchOptions: View {
    @ObservedObject var store: AccountStore
    let accounts: [ManagedAccount]
    let hasSharedGame: Bool
    let defaults: RobloxLaunchSettings
    @Binding var games: [UUID: LaunchSetGame]
    @Binding var settings: [UUID: RobloxLaunchSettings]
    var sharedServerNeedsChoice = false
    @State private var selectedID: UUID?

    var body: some View {
        if let id = accounts.first(where: { $0.id == selectedID })?.id ?? accounts.first?.id {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Account", selection: Binding(get: { id }, set: { selectedID = $0 })) {
                    ForEach(accounts) { account in
                        Text(needsChoice(account.id) ? "@\(account.username) · Choose server" : "@\(account.username)")
                            .tag(account.id)
                    }
                }
                AdaptivePanelRow(horizontalThreshold: 440) { _ in gameControls(id) }
                if needsChoice(id) {
                    Label("Choose a server for this game before launching.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let serverID = games[id]?.privateServerID,
                          let server = store.privateServers.first(where: { $0.id == serverID }) {
                    Text(LaunchReview.safeServerName(server) ?? "Saved server").foregroundStyle(.secondary)
                } else if games[id] != nil {
                    Text("Roblox chooses a public server").foregroundStyle(.secondary)
                }
                AdaptivePanelRow(horizontalThreshold: 520) { _ in serverControls(id) }
                LaunchSettingsOverrideEditor(
                    defaults: defaults,
                    overrideSettings: Binding(get: { settings[id] }, set: { settings[id] = $0 }),
                    customDescription: "Using settings for this account.",
                    defaultsDescription: "Using shared graphics and sound.",
                    resetTitle: "Use Shared Settings"
                )
            }
            .id(id)
        }
    }

    private func needsChoice(_ id: UUID) -> Bool {
        games[id]?.needsServerChoice(in: store.privateServers) ?? false
    }

    private func chooseGame(_ placeID: Int64, name: String?, for id: UUID) {
        var game = games[id] ?? LaunchSetGame(placeID: placeID, needsServerSelection: sharedServerNeedsChoice)
        game.selectGame(placeID: placeID, name: name)
        games[id] = game
    }

    @ViewBuilder private func gameControls(_ id: UUID) -> some View {
        Text(games[id] == nil && hasSharedGame ? "Uses the shared game" : "Game")
        ExperienceChooserButton(
            store: store,
            placeID: Binding(
                get: { games[id].map { String($0.placeID) } ?? "" },
                set: { value in
                    if let place = Int64(value), games[id]?.placeID != place {
                        chooseGame(place, name: nil, for: id)
                    }
                }
            ),
            knownName: games[id]?.displayGameName
        ) { experience in
            chooseGame(experience.placeID, name: experience.experienceName, for: id)
        }
    }

    @ViewBuilder private func serverControls(_ id: UUID) -> some View {
        if !store.privateServers.isEmpty {
            Menu("Choose Private Server") {
                ForEach(store.privateServers) { server in
                    Button(LaunchReview.safeServerName(server) ?? "Saved server") {
                        games[id] = LaunchSetGame(placeID: server.placeID, privateServerID: server.id)
                    }
                    .disabled(RobloxServerSelection.savedValue(server.link).persistedValue.isEmpty)
                }
            }
            .fixedSize()
        }
        if let game = games[id] {
            if needsChoice(id) || game.privateServerID != nil {
                Button("Use Public Server") { games[id]?.choosePublicServer() }
            }
            Button(hasSharedGame ? "Use Shared Game" : "Remove Game") { games[id] = nil }
        }
    }
}

struct BatchReadinessView: View {
    @ObservedObject var store: AccountStore
    var expectedID: UUID?

    var body: some View {
        if let reviewID = store.batchReviewID, expectedID == nil || expectedID == reviewID {
            let ready = store.accounts.filter { store.batchReadyIDs.contains($0.id) }
            VStack(alignment: .leading, spacing: 8) {
                Text(ready.isEmpty ? "No accounts are ready to launch" : "\(ready.count) ready to launch")
                    .fontWeight(.medium)
                if !ready.isEmpty {
                    FullWidthDisclosure("Ready accounts") {
                        Text(ready.map { "@\($0.username)" }.joined(separator: ", "))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !blocked.isEmpty {
                    FullWidthDisclosure("Accounts that need attention") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(blocked) { account in
                                if store.lastBatchResults[account.id]?.healthMessage != nil {
                                    BatchAccountIssueRow(store: store, account: account)
                                } else if let message = store.lastBatchResults[account.id]?.errorMessage {
                                    Text("@\(account.username): \(message)").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                if !ready.isEmpty {
                    Button("Launch Ready Accounts") {
                        Task { await store.launchReadyAccounts(expectedID: reviewID) }
                    }
                        .disabled(store.isBusyWithRoblox || store.robloxUpdateRecovery != nil)
                }
            }
        }
    }

    private var blocked: [ManagedAccount] {
        store.accounts.filter { store.lastBatchResults[$0.id]?.errorMessage != nil }
    }
}
