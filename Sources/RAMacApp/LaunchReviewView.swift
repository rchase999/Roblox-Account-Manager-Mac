import RAMacCore
import SwiftUI

extension View {
    /// Only the window that owns the request can present it. A recheck replaces
    /// the reviewed rows and their action ID without replacing the sheet.
    func launchReviewSheet(store: AccountStore, requestID: UUID?) -> some View {
        modifier(LaunchReviewPresentation(store: store, requestID: requestID))
    }
}

private struct LaunchReviewPresentation: ViewModifier {
    @ObservedObject var store: AccountStore
    let requestID: UUID?

    private struct Request: Identifiable { let id: UUID }

    func body(content: Content) -> some View {
        let sheet = Binding<Request?>(
            get: {
                guard let requestID, store.launchReviewRequestID == requestID else { return nil }
                return Request(id: requestID)
            },
            set: { item in
                if item == nil, let requestID { store.cancelLaunchReview(id: requestID) }
            }
        )
        content.sheet(item: sheet) { request in
            LaunchReviewView(store: store, requestID: request.id)
                .adaptiveSheet(width: 690, height: 560)
        }
        .onDisappear {
            if let requestID { store.cancelLaunchReview(id: requestID) }
        }
    }
}

struct LaunchReviewView: View {
    @ObservedObject var store: AccountStore
    let requestID: UUID

    var body: some View {
        VStack(spacing: 0) {
            if store.pendingBrowseID == requestID {
                NavigationStack {
                    PublicServerListView(
                        store: store, placeID: store.pendingBrowsePlaceID,
                        requiredSpaces: max(1, store.pendingBrowseCount)
                    ) { server in
                        Task { await store.reviewBrowsedServer(id: requestID, server: server) }
                    }
                }
                footer(nil)
            } else if let review = store.launchReview, review.requestID == requestID {
                BatchReadinessView.savedLaunch(store: store, review: review)
                    .disabled(store.isCheckingLaunchReview)
                if let notice = review.notice {
                    Label(notice, systemImage: "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.bar)
                }
                footer(review)
            } else {
                ProgressView("Checking launch…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                footer(nil)
            }
        }
    }

    private func footer(_ review: LaunchReview?) -> some View {
        HStack(spacing: 10) {
            Button("Cancel") { store.cancelLaunchReview(id: requestID) }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("cancel-launch-review")
            Spacer(minLength: 0)
            if let review {
                if store.isCheckingLaunchReview {
                    ProgressView().controlSize(.small).accessibilityLabel("Checking launch")
                }
                Button("Recheck") {
                    Task { await store.recheckLaunchReview(id: review.id) }
                }
                .disabled(store.isCheckingLaunchReview || store.isBusyWithRoblox)
                .accessibilityIdentifier("recheck-launch-review")
                let count = review.readyIDs.count
                Button(count == 1 ? "Launch 1 Ready Account" : "Launch \(count) Ready Accounts") {
                    Task { await store.confirmLaunchReview(id: review.id) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(count == 0 || review.playerIssue != nil || store.isCheckingLaunchReview || store.isBusyWithRoblox)
                .accessibilityIdentifier("confirm-launch-review")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

extension BatchReadinessView {
    /// A saved launch includes every requested account, even when no row is blocked.
    static func savedLaunch(store: AccountStore, review: LaunchReview) -> some View {
        let running = review.rows.filter { if case .running = $0.status { return true }; return false }.count
        let ready = review.readyIDs.count
        let blocked = review.rows.count - running - ready
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Review Launch").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(review.title).font(.headline).textSelection(.enabled)
                    Text("\(ready) ready  ·  \(blocked) need attention  ·  \(running) already running")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let issue = review.playerIssue {
                        Label(issue, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                if review.rows.isEmpty {
                    Text("No accounts are in this selection. Cancel and choose accounts before launching.")
                }
                ForEach(review.rows) { row in
                    Divider()
                    ReviewedAccountRow(store: store, reviewID: review.id, row: row)
                }
            }
            .padding(18)
        }
    }
}

private struct ReviewedAccountRow: View {
    @ObservedObject var store: AccountStore
    let reviewID: UUID
    let row: LaunchReview.Row
    @State private var signInAccount: ManagedAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(username).fontWeight(.semibold)
                Spacer(minLength: 0)
                status.fixedSize()
            }
            Text(destination)
            Text("\(settings)  ·  \(row.placementLabel)")
                .foregroundStyle(.secondary)
                .font(.callout)
            if case .blocked(let reason) = row.status {
                Text(reason).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if row.canChooseServer { serverMenu }
                if case .blocked = row.status, let health = store.accountHealth[row.id] {
                    if health.needsSignIn, let account = store.accounts.first(where: { $0.id == row.id }) {
                        Button("Sign In Again") { signInAccount = account }
                            .accessibilityLabel("Sign in again as \(username)")
                    } else if !health.isReady {
                        Button("Retry Check") { recheck() }
                            .accessibilityLabel("Retry check for \(username)")
                            .disabled(health == .checking)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .sheet(item: $signInAccount, onDismiss: {
            if store.accountHealth[row.id]?.isReady == true { recheck() }
        }) { account in
            AccountReauthenticationView(store: store, account: account)
        }
    }

    private var username: String {
        row.username.isEmpty ? "Missing account" : "@\(row.username)"
    }

    @ViewBuilder private var status: some View {
        switch row.status {
        case .ready:
            Label("Ready", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .blocked:
            Label("Needs attention", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        case .running:
            Label("Leave running", systemImage: "play.circle").foregroundStyle(.secondary)
        }
    }

    private var destination: String {
        guard let id = row.placeID else { return row.serverLabel }
        let game = row.gameName.map { "\($0) (\(id))" } ?? "Place \(id)"
        return "\(game)  ·  \(row.serverLabel)"
    }

    private var settings: String {
        let graphics: String
        switch row.settings.graphics {
        case .automatic: graphics = "Automatic graphics"
        case .manual: graphics = "Graphics \(min(10, max(1, row.settings.graphicsQuality))) of 10"
        case .unchanged: graphics = "Graphics unchanged"
        }
        let volume = min(1, max(0, row.settings.volume))
        let sound = row.settings.overridesVolume ? "Volume \(Int((volume * 100).rounded()))%" : "Volume unchanged"
        return "\(graphics)  ·  \(sound)"
    }

    private var serverMenu: some View {
        Menu("Choose Server") {
            Section("For this launch only") {
                Button("Let Roblox choose a public server") { chooseServer(nil) }
                ForEach(store.privateServers.filter { $0.placeID == row.placeID }) { server in
                    let id = server.id
                    let name = LaunchReview.safeServerName(server) ?? "Saved server"
                    Button("Private · \(name)") { chooseServer(id) }
                        .disabled(RobloxServerSelection.savedValue(server.link).persistedValue.isEmpty)
                }
            }
        }
        .fixedSize()
        .accessibilityLabel("Choose a server for \(username)")
    }

    private func chooseServer(_ id: UUID?) {
        Task { await store.chooseLaunchReviewServer(id: reviewID, accountID: row.id, privateServerID: id) }
    }

    private func recheck() {
        Task { await store.recheckLaunchReview(id: reviewID) }
    }
}
