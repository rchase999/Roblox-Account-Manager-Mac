import Foundation

public protocol AccountHealthChecking: Sendable {
    func check(_ account: ManagedAccount) async -> AccountHealth
}

public struct AccountHealthService: AccountHealthChecking, Sendable {
    private let vault: any SecretVault
    private let api: any RobloxAPIProviding

    public init(vault: any SecretVault, api: any RobloxAPIProviding) {
        self.vault = vault
        self.api = api
    }

    public func check(_ account: ManagedAccount) async -> AccountHealth {
        guard !Task.isCancelled else { return .unchecked }
        let session: String
        do {
            guard let saved = try vault.read(for: account.id), !saved.isEmpty else { return .signedOut }
            session = saved
        } catch {
            return Task.isCancelled ? .unchecked : .keychainUnavailable
        }
        do {
            try Task.checkCancellation()
            let user = try await api.authenticatedUser(cookie: session)
            try Task.checkCancellation()
            guard user.id == account.userID else { return .wrongAccount(actualUserID: user.id) }
            return .ready(lastChecked: Date())
        } catch is CancellationError {
            return .unchecked
        } catch RobloxAPIError.invalidSession {
            return .signedOut
        } catch {
            return Task.isCancelled ? .unchecked : .networkUnavailable
        }
    }
}
