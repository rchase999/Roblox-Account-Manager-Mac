import Foundation
import XCTest
@testable import RAMacApp
@testable import RAMacCore

@MainActor
final class AccountReconnectTests: XCTestCase {
    private let profile = ManagedAccount(userID: 42, username: "fixture", displayName: "Fixture")
    private let api = ReconnectAPI()
    private let vault = MemoryVault()

    private func makeStore(session: String? = nil) throws -> AccountStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let repository = AccountRepository(dataDirectory: directory)
        try repository.save([profile])
        if let session { try vault.save(session, for: profile.id) }
        return AccountStore(
            repository: repository, vault: vault, api: api, launcher: BatchMockLauncher(failingAccountID: nil),
            windowLayout: WindowLayoutController(repository: AppSmokeTestStorage())
        )
    }

    func testOfflineCheckCanRetryWithoutReplacingTheSession() async throws {
        let store = try makeStore(session: "offline-once")
        await store.checkAccount(profile)
        XCTAssertEqual(store.accountHealth[profile.id], .networkUnavailable)
        await store.checkAccount(profile)
        XCTAssertTrue(store.accountHealth[profile.id]?.isReady == true)
        XCTAssertEqual(try vault.read(for: profile.id), "offline-once")
    }

    func testRemovalDuringCheckCannotResurrectStatus() async throws {
        let store = try makeStore(session: "paused")
        let check = Task { await store.checkAccount(profile) }
        await fulfillment(of: [api.started], timeout: 2)
        store.remove(profile)
        await api.resume()
        await check.value
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(store.accountHealth[profile.id])
        XCTAssertNil(try vault.read(for: profile.id))
    }

    func testCancelledCheckDoesNotLeaveCheckingOrPublishSuccess() async throws {
        let store = try makeStore(session: "paused")
        let check = Task { await store.checkAccounts([profile.id]) }
        await fulfillment(of: [api.started], timeout: 2)
        XCTAssertEqual(store.accountHealth[profile.id], .checking)
        check.cancel()
        await api.resume()
        await check.value
        XCTAssertEqual(store.accountHealth[profile.id], .unchecked)
    }

    func testNewSignInInvalidatesOlderBatchCheck() async throws {
        let store = try makeStore(session: "paused-invalid")
        let check = Task { await store.checkAccounts([profile.id]) }
        await fulfillment(of: [api.started], timeout: 2)
        let saved = await store.replaceSession("new", for: profile)
        XCTAssertTrue(saved)
        await api.resume()
        await check.value
        XCTAssertTrue(store.accountHealth[profile.id]?.isReady == true)
        XCTAssertEqual(try vault.read(for: profile.id), "new")
    }

    func testCancelledSignInDoesNotChangeSavedSession() async throws {
        let store = try makeStore(session: "original")
        let replacement = Task { await store.replaceSession("paused", for: profile) }
        await fulfillment(of: [api.started], timeout: 2)
        replacement.cancel()
        await api.resume()
        let saved = await replacement.value
        XCTAssertFalse(saved)
        XCTAssertEqual(try vault.read(for: profile.id), "original")
        XCTAssertEqual(store.accounts.first, profile)
        XCTAssertNil(store.notice)
    }

    func testNewerSignInWinsWhenAnEarlierRequestFinishesLast() async throws {
        let store = try makeStore()
        let earlier = Task { await store.replaceSession("paused", for: profile) }
        await fulfillment(of: [api.started], timeout: 2)
        let saved = await store.replaceSession("new", for: profile)
        await api.resume()
        let staleSaved = await earlier.value
        XCTAssertTrue(saved)
        XCTAssertFalse(staleSaved)
        XCTAssertEqual(try vault.read(for: profile.id), "new")
        XCTAssertEqual(store.accounts.first?.username, "new")
    }

    func testRemovalDuringSignInCannotSaveAnOrphanedSession() async throws {
        let store = try makeStore()
        let replacement = Task { await store.replaceSession("paused", for: profile) }
        await fulfillment(of: [api.started], timeout: 2)
        store.remove(profile)
        await api.resume()
        let saved = await replacement.value
        XCTAssertFalse(saved)
        XCTAssertNil(try vault.read(for: profile.id))
        XCTAssertNil(store.accountHealth[profile.id])
    }

    func testAddingASessionCannotRecreateAPreviouslyRemovedProfile() async throws {
        let store = try makeStore()
        let adding = Task { try await store.importSession("paused") }
        await fulfillment(of: [api.started], timeout: 2)
        store.remove(profile)
        await api.resume()
        do {
            try await adding.value
            XCTFail("A removed profile should not be added back.")
        } catch is CancellationError {}
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(try vault.read(for: profile.id))
    }

    func testStaleWebSynchronizationDoesNotOverwriteNewSignIn() async throws {
        let store = try makeStore(session: "original")
        let revision = try XCTUnwrap(store.websiteSession(for: profile.id)?.revision)
        let sync = Task { await store.synchronizeWebSession(revision, cookie: "paused") }
        await fulfillment(of: [api.started], timeout: 2)
        let saved = await store.replaceSession("new", for: profile)
        XCTAssertTrue(saved)
        await api.resume()
        await sync.value
        XCTAssertEqual(try vault.read(for: profile.id), "new")
        XCTAssertTrue(store.accountHealth[profile.id]?.isReady == true)
    }

    func testClosingEarlierWebsiteWindowCannotOverwriteNewerSignIn() async throws {
        let store = try makeStore(session: "original")
        let revision = try XCTUnwrap(store.websiteSession(for: profile.id)?.revision)
        let saved = await store.replaceSession("new", for: profile)
        XCTAssertTrue(saved)
        await store.synchronizeWebSession(revision, cookie: "original")
        XCTAssertEqual(try vault.read(for: profile.id), "new")
    }

    func testCancelledActionsCannotUseAnEarlierReadyResult() async throws {
        let store = try makeStore(session: "original")
        await store.checkAccount(profile)
        XCTAssertTrue(store.accountHealth[profile.id]?.isReady == true)
        store.toggleBatchSelection(profile)
        let cancelled = Task { @MainActor in
            let website = await store.readyWebsiteAccount(from: [profile.id])
            await store.launchApp(account: profile)
            await store.launch(account: profile, placeText: "42", server: .automatic)
            await store.launchBatch(placeText: "42", server: .automatic)
            return website
        }
        cancelled.cancel()
        let website = await cancelled.value
        XCTAssertNil(website)
        let tickets = await api.ticketRequests
        XCTAssertEqual(tickets, 0)
    }
}

// Hold one synthetic response until the test changes the account or cancels its task.
private actor ReconnectAPI: RobloxAPIProviding {
    nonisolated let started = XCTestExpectation(description: "API request suspended")
    private var pending: CheckedContinuation<Void, Never>?
    private var offline = true

    func authenticatedUser(cookie: String) async throws -> RobloxUser {
        if cookie.hasPrefix("paused") {
            await withCheckedContinuation { continuation in
                pending = continuation
                started.fulfill()
            }
            if cookie == "paused-invalid" { throw RobloxAPIError.invalidSession }
        }
        if cookie == "offline-once" && offline {
            offline = false
            throw URLError(.notConnectedToInternet)
        }
        return RobloxUser(id: 42, name: cookie == "new" ? "new" : "fixture", displayName: "Fixture")
    }

    func resume() {
        pending?.resume()
        pending = nil
    }

    func avatarURL(userID: Int64) async -> URL? { nil }
    private(set) var ticketRequests = 0
    func authenticationTicket(cookie: String) async throws -> String {
        ticketRequests += 1
        throw RobloxAPIError.invalidResponse
    }
    func privateServerAccessCode(placeID: Int64, linkCode: String, cookie: String) async throws -> String {
        throw RobloxAPIError.invalidResponse
    }
}
