import RAMacCore
import SwiftUI

struct RunningAccountsView: View {
    @ObservedObject var store: AccountStore
    @State private var showsLastSession = false
    @State private var pendingResume: SessionSelection?
    @State private var reviewID: UUID?
    @State private var showsSaveLayout = false
    @State private var layoutName = ""
    @State private var layoutToRemove: NamedWindowLayout?

    var body: some View {
        List {
            if store.robloxUpdateRecovery == nil {
                PlayerStatusView(store: store)
                    .padding(.vertical, 4)
            }
            Section("Running") {
                if runningAccounts.isEmpty {
                    Text("No Roblox accounts are running.").foregroundStyle(.secondary)
                }
                ForEach(runningAccounts) { account in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(account.title).fontWeight(.medium)
                            Text(launchTarget(for: account)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Bring to Front") { Task { await store.bringToFront(account) } }
                            .accessibilityLabel("Bring Roblox for @\(account.username) to front")
                        Button("Stop", role: .destructive) { Task { await store.stop(account) } }
                            .accessibilityLabel("Stop Roblox for @\(account.username)")
                            .disabled(store.isBusyWithRoblox)
                    }
                    .padding(.vertical, 4)
                }
            }
            if !sessionAccounts.isEmpty {
                Section("Last Session") {
                    Button("Review Last Session…") { showsLastSession = true }
                        .disabled(store.isBusyWithRoblox)
                }
            }
            if !runningAccounts.isEmpty || !store.namedWindowLayouts.isEmpty {
                Section("Window Layouts") {
                    if !runningAccounts.isEmpty {
                        Button("Save Current Window Layout…") {
                            layoutName = ""
                            showsSaveLayout = true
                        }
                        .disabled(store.isBusyWithRoblox)
                    }
                    ForEach(store.namedWindowLayouts) { layout in
                        HStack {
                            Text(layout.name)
                            Spacer()
                            Button("Apply") { Task { await store.applyWindowLayout(layout) } }
                                .accessibilityLabel("Apply \(layout.name)")
                                .disabled(store.isBusyWithRoblox || !layout.assignments.contains {
                                    store.runningAccountIDs.contains($0.accountID)
                                })
                            Menu {
                                Button("Delete Layout", role: .destructive) { layoutToRemove = layout }
                            } label: {
                                Label("Options for \(layout.name)", systemImage: "ellipsis")
                                    .labelStyle(.iconOnly)
                            }
                            .menuIndicator(.hidden)
                        }
                    }
                }
            }
            if !batchAccounts.isEmpty {
                Section("Last Batch") {
                    ForEach(batchAccounts) { account in
                        if let result = store.lastBatchResults[account.id] {
                            if result.healthMessage != nil {
                                BatchAccountIssueRow(store: store, account: account)
                            } else {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(account.title).fontWeight(.medium)
                                    Text(result.errorMessage ?? result.label).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if !store.batchReadyIDs.isEmpty {
                        BatchReadinessView(store: store)
                    } else if store.canRetryLastBatch {
                        Button(store.lastBatchResults.values.contains(.started) ? "Retry Failed Accounts" : "Retry Batch") {
                            Task {
                                guard store.launchReviewRequestID == nil else { return }
                                let id = UUID()
                                reviewID = id
                                await store.retryLastBatch(requestID: id)
                            }
                        }
                        .disabled(store.launchReviewRequestID != nil)
                        .accessibilityIdentifier("retry-last-batch")
                    }
                }
            }
        }
        .listStyle(.inset)
        .buttonStyle(.bordered)
        .frame(minWidth: 540, minHeight: 280)
        .robloxUpdateRecovery(store)
        .launchReviewSheet(store: store, requestID: reviewID)
        .sheet(isPresented: $showsLastSession, onDismiss: reviewSessionSelection) {
            LastSessionView(store: store, records: sessionAccounts) { selection in
                pendingResume = selection
            }
            .adaptiveSheet(width: 580, height: 440)
        }
        .sheet(isPresented: $showsSaveLayout) { saveLayoutSheet }
        .confirmationDialog(
            "Delete \(layoutToRemove?.name ?? "this layout")?",
            isPresented: Binding(
                get: { layoutToRemove != nil },
                set: { if !$0 { layoutToRemove = nil } }
            )
        ) {
            Button("Delete Layout", role: .destructive) {
                if let layout = layoutToRemove { store.removeWindowLayout(layout) }
                layoutToRemove = nil
            }
            Button("Cancel", role: .cancel) { layoutToRemove = nil }
        }
        .task {
            while !Task.isCancelled {
                await store.pollRunningAccounts()
                do { try await Task.sleep(for: .seconds(3)) }
                catch { return }
            }
        }
    }

    private var runningAccounts: [ManagedAccount] {
        store.accounts.filter { store.runningAccountIDs.contains($0.id) }
    }

    private var batchAccounts: [ManagedAccount] {
        store.accounts.filter { store.lastBatchResults[$0.id] != nil }
    }

    private var sessionAccounts: [SessionLaunch] {
        store.lastSession.filter { record in store.accounts.contains { $0.id == record.accountID } }
    }

    // Present the review from this window only after the selection sheet closes.
    private func reviewSessionSelection() {
        guard let selection = pendingResume else { return }
        pendingResume = nil
        let id = UUID()
        reviewID = id
        Task {
            await store.resumeLastSession(
                accountIDs: selection.accountIDs,
                useAnotherPublicServer: selection.useAnotherPublicServer,
                requestID: id
            )
        }
    }

    private var saveLayoutSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save Window Layout").font(.headline)
            TextField("Name", text: $layoutName)
            HStack {
                Spacer()
                Button("Cancel") { showsSaveLayout = false }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    Task {
                        if await store.captureWindowLayout(name: layoutName) { showsSaveLayout = false }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(layoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isBusyWithRoblox)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private func launchTarget(for account: ManagedAccount) -> String {
        guard let target = store.activeLaunchTargets[account.id] else { return "Roblox app" }
        let game = store.experiences.first { $0.placeID == target.placeID }?.experienceName
            ?? "Place \(target.placeID)"
        return target.targetKind == .privateServer ? "Launched \(game) · Private server" : "Launched \(game)"
    }
}

struct SessionSelection {
    let accountIDs: Set<UUID>
    let useAnotherPublicServer: Bool
}

struct LastSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: AccountStore
    let records: [SessionLaunch]
    let onReview: (SessionSelection) -> Void
    @State private var selectedIDs = Set<UUID>()
    @State private var useAnotherPublicServer = false

    var body: some View {
        let eligible = selectedIDs.intersection(records.map(\.accountID)).subtracting(store.runningAccountIDs)
        let publicRecords = records.filter { !$0.usesPrivateServer && $0.publicJobID != nil }
        let canUseFallback = publicRecords.contains { eligible.contains($0.accountID) }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Resume Last Session").font(.headline).accessibilityAddTraits(.isHeader)
                if !publicRecords.isEmpty {
                    Toggle("Use another public server if the last one is full or gone", isOn: $useAnotherPublicServer)
                        .toggleStyle(.checkbox)
                        .disabled(!canUseFallback)
                        .help("Applies only to selected accounts that used a specific public server.")
                        .accessibilityIdentifier("resume-public-fallback")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            Divider()
            List(records) { record in
                if let account = store.accounts.first(where: { $0.id == record.accountID }) {
                    let isRunning = store.runningAccountIDs.contains(account.id)
                    Toggle(isOn: Binding(
                        get: { !isRunning && selectedIDs.contains(account.id) },
                        set: {
                            store.invalidateLaunchRetries()
                            if $0 { selectedIDs.insert(account.id) } else { selectedIDs.remove(account.id) }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(LaunchReview.safeName(account.username).map { "@\($0)" } ?? "Account")
                                    .fontWeight(.medium)
                                Spacer(minLength: 8)
                                if isRunning { Label("Leave running", systemImage: "play.circle").fixedSize() }
                            }
                            Text(destinationName(record)).foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .toggleStyle(.checkbox)
                    .disabled(isRunning)
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("\(eligible.count) selected").foregroundStyle(.secondary)
                Button("Review Launch") {
                    onReview(SessionSelection(
                        accountIDs: eligible, useAnotherPublicServer: canUseFallback && useAnotherPublicServer
                    ))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(eligible.isEmpty || store.isBusyWithRoblox)
                .accessibilityIdentifier("review-last-session")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .onAppear {
            selectedIDs = Set(records.map(\.accountID)).subtracting(store.runningAccountIDs)
            useAnotherPublicServer = false
        }
        .onChange(of: canUseFallback) { if !$0 { useAnotherPublicServer = false } }
        .onChange(of: useAnotherPublicServer) { _ in store.invalidateLaunchRetries() }
    }

    private func destinationName(_ record: SessionLaunch) -> String {
        guard let placeID = record.placeID else { return "Roblox app" }
        let name = store.experiences.first { $0.placeID == placeID }?.experienceName.flatMap(LaunchReview.safeName)
        let game = name.map { "\($0) (\(placeID))" } ?? "Place \(placeID)"
        if record.usesPrivateServer { return "\(game) · Private server" }
        return record.publicJobID == nil ? "\(game) · Public matchmaking" : "\(game) · Last public server"
    }
}

struct BatchAccountIssueRow: View {
    @ObservedObject var store: AccountStore
    let account: ManagedAccount
    @State private var showsSignIn = false

    var body: some View {
        let health = store.accountHealth[account.id] ?? .unchecked
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(account.title).fontWeight(.medium)
                Text(health.launchIssue).foregroundStyle(.secondary)
            }
            Spacer()
            if health.needsSignIn {
                Button("Sign In Again") { showsSignIn = true }
                    .accessibilityLabel("Sign in again as @\(account.username)")
            } else if !health.isReady {
                Button("Retry Check") { Task { await store.checkAccount(account) } }
                    .accessibilityLabel("Retry sign-in check for @\(account.username)")
                    .disabled(health == .checking)
            }
        }
        .sheet(isPresented: $showsSignIn) {
            AccountReauthenticationView(store: store, account: account)
        }
    }
}

extension View {
    func robloxUpdateRecovery(_ store: AccountStore) -> some View {
        modifier(RobloxUpdateRecoveryPresentation(store: store))
    }
}

// Retrying clears the recovery banner before preflight completes. Keep the
// presentation on the originating window for the lifetime of the review.
private struct RobloxUpdateRecoveryPresentation: ViewModifier {
    @ObservedObject var store: AccountStore
    @State private var reviewID: UUID?

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                RobloxUpdateRecoveryView(store: store) {
                    Task {
                        guard store.launchReviewRequestID == nil else { return }
                        let id = UUID()
                        reviewID = id
                        await store.retryAfterRobloxUpdate(requestID: id)
                    }
                }
            }
            .launchReviewSheet(store: store, requestID: reviewID)
    }
}

struct PlayerStatusView: View {
    @ObservedObject var store: AccountStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                status
                Spacer(minLength: 4)
                if store.playerStatus != .checking {
                    PlayerVersionButton(store: store, recovering: false)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Check Roblox Player version")
                }
            }
            switch store.playerStatus {
            case .outdated(let message):
                guidance(message)
                OpenPlayerUpdaterButton(store: store, recovering: false)
                    .controlSize(.small)
            case .unavailable(let message):
                guidance(message)
            case .missing:
                guidance("Install Roblox Player from roblox.com, then check again.")
            case .updating:
                guidance("When the update finishes, check the version again.")
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch store.playerStatus {
        case .unchecked:
            Label("Player not checked", systemImage: "questionmark.circle")
        case .checking:
            ProgressView().controlSize(.small)
            Text("Checking Roblox Player…")
        case .ready:
            Label("Roblox Player ready", systemImage: "checkmark.circle")
        case .missing:
            Label("Player not installed", systemImage: "arrow.down.circle")
        case .outdated:
            Label("Player update required", systemImage: "exclamationmark.triangle")
        case .unavailable:
            Label("Player check unavailable", systemImage: "questionmark.circle")
        case .updating:
            Label("Player updater opened", systemImage: "arrow.down.circle")
        }
    }

    private func guidance(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct PlayerVersionButton: View {
    @ObservedObject var store: AccountStore
    let recovering: Bool

    var body: some View {
        Button {
            Task {
                if recovering { await store.checkRobloxUpdate() }
                else { await store.checkPlayer() }
            }
        } label: {
            Label("Check Roblox Version", systemImage: "arrow.clockwise")
        }
        .disabled(store.playerStatus == .checking || store.robloxUpdateRecovery == .checking)
    }
}

private struct OpenPlayerUpdaterButton: View {
    @ObservedObject var store: AccountStore
    let recovering: Bool

    var body: some View {
        Button("Open Roblox Updater") {
            Task {
                if recovering { await store.checkRobloxUpdate(openUpdater: true) }
                else { await store.checkPlayer(openUpdater: true) }
            }
        }
        .disabled(!store.canOpenPlayerUpdater)
        .help("Finish active games and close Roblox Player before updating.")
    }
}

private struct RobloxUpdateRecoveryView: View {
    @ObservedObject var store: AccountStore
    let retry: () -> Void

    var body: some View {
        if let recovery = store.robloxUpdateRecovery {
            VStack(alignment: .leading, spacing: 8) {
                Text("Roblox Update").font(.headline)
                switch recovery {
                case .waiting(let message, let canOpenUpdater):
                    Text(message).foregroundStyle(.secondary)
                    HStack {
                        Button("Dismiss") { store.cancelRobloxUpdateRecovery() }
                        Spacer()
                        if canOpenUpdater {
                            OpenPlayerUpdaterButton(store: store, recovering: true)
                        }
                        PlayerVersionButton(store: store, recovering: true)
                    }
                case .checking:
                    ProgressView("Checking Roblox version…").controlSize(.small)
                case .ready:
                    HStack {
                        Text("Roblox is up to date.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Dismiss") { store.cancelRobloxUpdateRecovery() }
                        Button("Retry Launch", action: retry)
                            .disabled(store.isBusyWithRoblox || store.launchReviewRequestID != nil)
                            .accessibilityIdentifier("retry-after-player-update")
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }
}
