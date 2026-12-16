import RAMacCore
import SwiftUI

struct AccountHealthRow: View {
    @ObservedObject var store: AccountStore
    let account: ManagedAccount
    @State private var showsSignIn = false

    var body: some View {
        AdaptivePanelRow(horizontalThreshold: 440, spacing: 8) { compact in
            Label(statusText, systemImage: statusSymbol)
                .foregroundStyle(statusColor)
                .accessibilityLabel("Account status: \(statusText)")
            if !compact { Spacer(minLength: 0) }
            HStack {
                signInControls
            }
        }
        .sheet(isPresented: $showsSignIn) {
            AccountReauthenticationView(store: store, account: account)
        }
    }

    @ViewBuilder
    private var signInControls: some View {
        Button(health == .networkUnavailable || health == .keychainUnavailable ? "Retry Check" : "Check Account") {
            Task { await store.checkAccount(account) }
        }
        .disabled(isChecking)
        .accessibilityLabel("Check sign-in for @\(account.username)")
        if health.needsSignIn {
            Button("Sign In Again") { showsSignIn = true }
                .accessibilityLabel("Sign in again as @\(account.username)")
        }
    }

    private var health: AccountHealth { store.accountHealth[account.id] ?? .unchecked }
    private var isChecking: Bool { if case .checking = health { return true }; return false }
    private var statusText: String {
        switch health {
        case .unchecked: return "Not checked"
        case .checking: return "Checking"
        case .ready(let date): return "Ready, checked \(date.formatted(date: .omitted, time: .shortened))"
        case .signedOut: return "Signed out"
        case .wrongAccount: return "Different account detected"
        case .networkUnavailable: return "Could not reach Roblox"
        case .keychainUnavailable: return "Unlock your Mac or allow Keychain access"
        }
    }
    private var statusSymbol: String {
        switch health {
        case .ready: return "checkmark.circle"
        case .signedOut, .wrongAccount: return "exclamationmark.triangle"
        case .checking: return "arrow.clockwise"
        case .networkUnavailable: return "wifi.exclamationmark"
        case .keychainUnavailable: return "lock"
        case .unchecked: return "questionmark.circle"
        }
    }
    private var statusColor: Color {
        switch health {
        case .signedOut, .wrongAccount: return .red
        default: return .secondary
        }
    }
}

extension AccountHealth {
    var needsSignIn: Bool {
        switch self {
        case .signedOut, .wrongAccount: return true
        default: return false
        }
    }

    var launchIssue: String {
        switch self {
        case .signedOut: return "Signed out. Sign in again to launch."
        case .wrongAccount: return "A different account signed in. Sign in as this account."
        case .networkUnavailable: return "Could not reach Roblox. Check your connection and try again."
        case .keychainUnavailable: return "Unlock your Mac or allow Keychain access, then retry the check."
        case .checking: return "Checking the sign-in…"
        case .ready: return "Ready to retry."
        case .unchecked: return "Check this account and try again."
        }
    }
}

struct AccountReauthenticationView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: AccountStore
    let account: ManagedAccount
    @StateObject private var browser = LoginBrowserModel()
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Sign in as @\(account.username).")
                    .foregroundStyle(.secondary)
                ZStack {
                    RobloxLoginWebView(model: browser)
                    if browser.isLoading { ProgressView().controlSize(.large) }
                }
                .appRoundedPanel()
                HStack {
                    if saveTask != nil {
                        ProgressView().controlSize(.small)
                        Text("Checking sign-in…")
                    } else {
                        Text(browser.hasSession ? "Ready to save" : "Sign in above to continue")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Save and Continue") {
                        saveTask = Task {
                            defer { saveTask = nil }
                            guard let cookie = await browser.sessionCookie(), !Task.isCancelled else { return }
                            if await store.replaceSession(cookie, for: account) { dismiss() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!browser.hasSession || saveTask != nil)
                }
            }
            .padding(.horizontal, AppGeometry.windowEdgeControlInset)
            .padding(.top, AppGeometry.windowContentInset)
            .padding(.bottom, AppGeometry.windowEdgeControlInset)
            .navigationTitle("Sign In Again as @\(account.username)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        saveTask?.cancel()
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .adaptiveSheet(width: 820, height: 620)
        .onDisappear { saveTask?.cancel() }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            browser.updateSessionState()
        }
    }
}
