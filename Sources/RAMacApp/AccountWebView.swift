import RAMacCore
import SwiftUI
import WebKit

struct AccountWebsiteWindow: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: AccountStore
    let request: AccountWebsiteRequest
    @StateObject private var model = AccountWebSessionModel()
    @State private var hasLoaded = false
    @State private var selectedDestination: AccountWebsiteDestination

    init(store: AccountStore, request: AccountWebsiteRequest) {
        self.store = store
        self.request = request
        _selectedDestination = State(initialValue: request.destination)
    }

    private var account: ManagedAccount? {
        store.accounts.first(where: { $0.id == request.accountID })
    }

    var body: some View {
        Group {
            if let account {
                VStack(spacing: 0) {
                    identityBar(account)
                    Divider()
                    AccountWebsiteRepresentable(
                        model: model,
                        store: store,
                        accountID: account.id,
                        destination: request.destination.url
                    )
                    .overlay {
                        if model.isLoading {
                            ProgressView().controlSize(.large)
                        } else if let errorMessage = model.errorMessage {
                            VStack(spacing: 10) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.system(size: 28))
                                    .foregroundStyle(.secondary)
                                Text("Roblox Could Not Load")
                                    .font(.title2.weight(.semibold))
                                Text(errorMessage)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 500)
                                Button("Try Again") { model.reload() }
                            }
                            .padding(28)
                            .background(Color(nsColor: .windowBackgroundColor))
                        }
                    }
                }
                .navigationTitle("Roblox Website as @\(account.username)")
                .toolbar { browserToolbar(account) }
                .confirmationDialog(
                    "Open \(model.pendingExternalDestination)?",
                    isPresented: Binding(
                        get: { model.pendingExternalURL != nil },
                        set: { if !$0 { model.pendingExternalURL = nil } }
                    )
                ) {
                    Button("Open in Default Browser") { model.openPendingExternalURL() }
                    Button("Cancel", role: .cancel) { model.pendingExternalURL = nil }
                } message: {
                    Text("The Roblox page requested this address. It will open in your default browser. Your managed account sign-in will not be shared.")
                }
                .confirmationDialog(
                    "Open this Roblox game?",
                    isPresented: Binding(
                        get: { model.pendingManagedLaunch != nil },
                        set: { if !$0 { model.pendingManagedLaunch = nil } }
                    )
                ) {
                    Button("Open with @\(account.username)") {
                        guard let launchRequest = model.pendingManagedLaunch else { return }
                        model.pendingManagedLaunch = nil
                        Task {
                            await store.launchFromWebsite(
                                accountID: account.id,
                                request: launchRequest
                            )
                        }
                    }
                    Button("Cancel", role: .cancel) { model.pendingManagedLaunch = nil }
                } message: {
                    Text("The Roblox page requested a native launch. Confirm that you want to use this managed account.")
                }
                .onChange(of: model.pendingManagedLaunch) { request in
                    if request != nil { store.invalidateLaunchRetries() }
                }
                .onChange(of: model.hasUnsupportedRobloxLaunch) { isUnsupported in
                    guard isUnsupported else { return }
                    model.hasUnsupportedRobloxLaunch = false
                    store.notice = AccountStore.Notice(
                        title: "This Roblox Play link could not be read",
                        message: "The manager did not open the normal Roblox app because it could use the wrong account. Return to the game page and try again."
                    )
                }
                .onDisappear { synchronizeAndClear() }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.questionmark")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Account Not Found").font(.title2.weight(.semibold))
                    Text("This managed account is no longer available.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .robloxUpdateRecovery(store)
    }

    private func identityBar(_ account: ManagedAccount) -> some View {
        HStack(spacing: 10) {
            AsyncImage(url: account.avatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(account.title).fontWeight(.semibold)
                Text("@\(account.username)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if store.isRunning(account) {
                Label("Running", systemImage: "play.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if store.isWorking {
                ProgressView()
                    .controlSize(.small)
                Text(store.launchStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("This window uses only this account's temporary Roblox sign-in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, AppGeometry.windowEdgeControlInset)
        .padding(.vertical, AppGeometry.compactInset)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private func browserToolbar(_ account: ManagedAccount) -> some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { model.goBack() }
                .disabled(!model.canGoBack)
            Button("Forward", systemImage: "chevron.right") { model.goForward() }
                .disabled(!model.canGoForward)
            Button("Reload", systemImage: "arrow.clockwise") { model.reload() }
        }
        ToolbarItem(placement: .primaryAction) {
            Picker("Roblox website section", selection: $selectedDestination) {
                Text("Home").tag(AccountWebsiteDestination.home)
                Text("Profile").tag(AccountWebsiteDestination.profile)
                Text("Settings").tag(AccountWebsiteDestination.settings)
                Text("Security").tag(AccountWebsiteDestination.security)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .onChange(of: selectedDestination) { model.load($0) }
        }
        ToolbarItem(placement: .primaryAction) {
            Button("Close") {
                synchronizeAndClear()
                dismiss()
            }
        }
    }

    private func synchronizeAndClear() {
        guard !hasLoaded else { return }
        hasLoaded = true
        Task {
            if let revision = model.sessionRevision {
                let cookie = await model.currentSession()
                await store.synchronizeWebSession(revision, cookie: cookie)
            }
            await model.clear()
        }
    }
}

private struct AccountWebsiteRepresentable: NSViewRepresentable {
    @ObservedObject var model: AccountWebSessionModel
    let store: AccountStore
    let accountID: UUID
    let destination: URL

    func makeNSView(context: Context) -> NSView {
        guard let session = try? store.websiteSession(for: accountID) else {
            let label = NSTextField(labelWithString: "This account is signed out. Close this window and use Sign In Again.")
            label.alignment = .center
            return label
        }
        model.sessionRevision = session.revision
        return model.configure(session: session.cookie, destination: destination)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
