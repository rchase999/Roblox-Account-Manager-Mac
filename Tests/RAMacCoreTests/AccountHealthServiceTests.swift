import Security
import XCTest
@testable import RAMacCore

final class AccountHealthServiceTests: XCTestCase {
    private let account = ManagedAccount(userID: 42, username: "fixture", displayName: "Example")

    func testDeniedLockedAndCancelledKeychainAccessNeverStartAnAPIRequest() async {
        for status in [errSecAuthFailed, errSecInteractionNotAllowed, errSecUserCanceled] {
            let service = AccountHealthService(
                vault: FixtureVault(value: .failure(.unexpectedStatus(status))),
                api: FixtureAPI()
            )
            let result = await service.check(account)
            XCTAssertEqual(result, .keychainUnavailable)
            XCTAssertFalse(result.isReady)
        }
    }

    func testEmptyAndInvalidSessionsNeedSignIn() async {
        for value in [nil, ""] {
            let service = AccountHealthService(vault: FixtureVault(value: .success(value)), api: FixtureAPI())
            let result = await service.check(account)
            XCTAssertEqual(result, .signedOut)
        }
        let expired = await check { throw RobloxAPIError.invalidSession }
        XCTAssertEqual(expired, .signedOut)
    }

    func testOfflineAndCancellationAreDistinctFromSignInIssues() async {
        let offline = await check { throw URLError(.notConnectedToInternet) }
        let cancelled = await check { throw CancellationError() }
        XCTAssertEqual(offline, .networkUnavailable)
        XCTAssertEqual(cancelled, .unchecked)
    }

    func testReadyRequiresTheExpectedRobloxIdentity() async {
        let mismatch = await check { RobloxUser(id: 43, name: "other", displayName: "Other") }
        let correct = await check { RobloxUser(id: 42, name: "renamed", displayName: "Renamed") }
        XCTAssertEqual(mismatch, .wrongAccount(actualUserID: 43))
        XCTAssertTrue(correct.isReady)
    }

    func testKeychainDenialDoesNotMarkAccountSignedOutOrConsumeSpace() async {
        let ready = ManagedAccount(userID: 43, username: "other", displayName: "Other")
        let assessments = await JoinAssessmentService().assess(
            target: PlayerJoinTarget(
                placeID: 1, jobID: "job",
                verification: .verifiedPublic(.init(id: "job", maxPlayers: 10, playing: 9))
            ),
            accounts: [account, ready],
            health: [account.id: .keychainUnavailable, ready.id: .ready(lastChecked: Date())],
            runningAccountIDs: []
        )
        XCTAssertEqual(assessments.map(\.state), [.statusUnknown, .expectedToJoin])
        XCTAssertTrue(assessments.first?.explanation.contains("Keychain") == true)
    }

    private func check(_ response: @escaping @Sendable () throws -> RobloxUser) async -> AccountHealth {
        let service = AccountHealthService(
            vault: FixtureVault(value: .success("fixture")),
            api: FixtureAPI(response: response)
        )
        return await service.check(account)
    }

    private struct FixtureVault: SecretVault {
        let value: Result<String?, SecretVaultError>

        func read(for accountID: UUID) throws -> String? { try value.get() }
        func save(_ secret: String, for accountID: UUID) throws { XCTFail("Unexpected write") }
        func delete(for accountID: UUID) throws { XCTFail("Unexpected removal") }
        func readPrivateServerCapabilities() throws -> [String: String] { [:] }
        func savePrivateServerCapabilities(_ capabilities: [String: String]) throws { XCTFail("Unexpected write") }
    }

    private struct FixtureAPI: RobloxAPIProviding {
        var response: @Sendable () throws -> RobloxUser = {
            XCTFail("Unexpected request")
            throw RobloxAPIError.invalidResponse
        }

        func authenticatedUser(cookie rawCookie: String) async throws -> RobloxUser { try response() }
        func avatarURL(userID: Int64) async -> URL? { nil }
        func authenticationTicket(cookie rawCookie: String) async throws -> String { throw RobloxAPIError.invalidResponse }
        func privateServerAccessCode(placeID: Int64, linkCode: String, cookie rawCookie: String) async throws -> String {
            throw RobloxAPIError.invalidResponse
        }
    }
}
