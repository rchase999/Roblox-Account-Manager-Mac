import Foundation
import XCTest
@testable import RAMacApp
@testable import RAMacCore

@MainActor
final class LaunchReviewTests: XCTestCase {
    private struct Fixture {
        let store: AccountStore
        let api: BatchMockAPI
        let launcher: BatchMockLauncher
        let placer: BatchRecordingWindowPlacer
        let ids: [UUID]
    }

    private func fixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "launch-review-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        let repo = AccountRepository(dataDirectory: directory)
        let vault = MemoryVault()
        let accounts = ["Alex", "Bea", "Cam", "Dev"].enumerated().map { index, name in
            ManagedAccount(userID: Int64(index + 1), username: name, displayName: name, group: "Crew")
        }
        try repo.save(accounts)
        for account in accounts { try vault.save("cookie-\(account.userID)", for: account.id) }
        let api = BatchMockAPI()
        let launcher = BatchMockLauncher(failingAccountID: nil)
        let placer = BatchRecordingWindowPlacer()
        let layout = WindowLayoutController(
            repository: BatchMemoryWindowLayoutRepository(),
            displayProvider: BatchStaticDisplayProvider(
                snapshotValue: ConnectedDisplaySnapshot(displays: [batchTestDisplay], accessibilityReferenceTop: 1000)
            ),
            placer: placer, permissionManager: BatchAccessibilityPermissionManager()
        )
        let store = AccountStore(
            repository: repo, vault: vault, api: api, launcher: launcher,
            experienceMetadataProvider: ExperienceMetadataMock(),
            windowLayout: layout, settingsDefaults: defaults
        )
        layout.assign(accountID: accounts[0].id, to: batchTestDisplay, region: .left)
        return Fixture(store: store, api: api, launcher: launcher, placer: placer, ids: accounts.map(\.id))
    }

    private func assertNoLaunch(_ f: Fixture, file: StaticString = #filePath, line: UInt = #line) async {
        let ticketCount = await f.api.maximumConcurrentTicketRequests()
        let attempts = await f.launcher.orderedAttemptedAccountIDs()
        let stops = await f.launcher.batchStopRequestCount()
        let versions = await f.launcher.versionRequests()
        let placements = await f.placer.recordedRequests()
        XCTAssertEqual(ticketCount, 0, file: file, line: line)
        XCTAssertTrue(attempts.isEmpty, file: file, line: line)
        XCTAssertEqual(stops, 0, file: file, line: line)
        XCTAssertFalse(versions.contains(true), file: file, line: line)
        XCTAssertTrue(placements.isEmpty, file: file, line: line)
        XCTAssertTrue(f.store.lastSession.isEmpty, file: file, line: line)
        XCTAssertTrue(f.store.experiences.isEmpty, file: file, line: line)
    }

    func testPinnedMixedSetShowsEveryRequestedAccountAndOnlyLaunchesReadyRows() async throws {
        let f = try fixture()
        let link = "https://www.roblox.com/games/222?privateServerLinkCode=hidden-marker"
        let saved = await f.store.savePrivateServer(name: "Harbor", link: link)
        let server = try XCTUnwrap(saved)
        await f.launcher.simulateRunning(accountID: f.ids[3])
        await f.store.refreshRunningInstances()
        let set = LaunchSet(
            name: "Weekend", accountIDs: [f.ids[0]], groupNames: ["Crew"], placeID: 111,
            isPinned: true,
            accountGames: [
                f.ids[1]: LaunchSetGame(placeID: 222, privateServerID: server.id),
                f.ids[2]: LaunchSetGame(placeID: 222, needsServerSelection: true)
            ]
        )
        f.store.search = "Alex"
        await f.store.runLaunchSet(set)
        let review = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(review.rows.count, 4)
        XCTAssertEqual(review.readyIDs, [f.ids[0], f.ids[1]])
        XCTAssertEqual(review.rows.first { $0.id == f.ids[0] }?.status, .ready)
        let bea = try XCTUnwrap(review.rows.first { $0.id == f.ids[1] })
        XCTAssertEqual(bea.placeID, 222)
        XCTAssertTrue(bea.serverLabel.localizedCaseInsensitiveContains("private"))
        XCTAssertTrue(bea.serverLabel.contains("Harbor"))
        let cam = try XCTUnwrap(review.rows.first { $0.id == f.ids[2] })
        guard case .blocked = cam.status else { return XCTFail("A server is required") }
        XCTAssertTrue(cam.canChooseServer)
        XCTAssertEqual(review.rows.first { $0.id == f.ids[3] }?.status, .running)
        XCTAssertFalse(String(reflecting: review).contains("hidden-marker"))
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: review.id)
        let launched = await f.launcher.launchesByAccount()
        XCTAssertEqual(Set(launched.keys), review.readyIDs)
        XCTAssertTrue(launched[f.ids[0]]?.url.absoluteString.contains("placeId%3D111") == true)
        XCTAssertTrue(launched[f.ids[1]]?.url.absoluteString.contains("RequestPrivateGame") == true)
        XCTAssertTrue(f.store.runningAccountIDs.contains(f.ids[3]))
        let stops = await f.launcher.batchStopRequestCount()
        XCTAssertEqual(stops, 0)
    }

    func testCancelAndStaleConfirmOfAllReadySetHaveNoLaunchEffects() async throws {
        let f = try fixture()
        let set = LaunchSet(name: "Together", groupNames: ["Crew"], placeID: 111)
        await f.store.runLaunchSet(set)
        let review = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(review.readyIDs, Set(f.ids))
        f.store.cancelLaunchReview(id: review.requestID)
        await f.store.confirmLaunchReview(id: review.id)
        XCTAssertNil(f.store.launchReview)
        XCTAssertNil(f.store.launchReviewRequestID)
        await assertNoLaunch(f)
    }

    func testGameLibraryStillLaunchesWithoutASavedSetReview() async throws {
        let f = try fixture()
        await f.store.launchFromLibrary(accountIDs: [f.ids[0]], placeID: 111, server: .automatic)
        XCTAssertNil(f.store.launchReviewRequestID)
        let attempts = await f.launcher.orderedAttemptedAccountIDs()
        XCTAssertEqual(attempts, [f.ids[0]])
    }

    func testCancelWhileCheckingPlayerDiscardsThePendingResult() async throws {
        let f = try fixture()
        let set = LaunchSet(name: "Pending", groupNames: ["Crew"], placeID: 111)
        let requestID = UUID()
        let checking = expectation(description: "Player check started")
        await f.launcher.pauseNextVersionCheck { checking.fulfill() }
        let pending = Task { await f.store.runLaunchSet(set, requestID: requestID) }
        await fulfillment(of: [checking], timeout: 2)
        XCTAssertTrue(f.store.isCheckingLaunchReview)
        f.store.cancelLaunchReview(id: requestID)
        await f.launcher.resumeVersionCheck()
        _ = await pending.value
        XCTAssertNil(f.store.launchReview)
        XCTAssertNil(f.store.launchReviewRequestID)
        XCTAssertFalse(f.store.isCheckingLaunchReview)
        await assertNoLaunch(f)
    }

    func testRecheckKeepsTheOriginatingWindowButRejectsItsObsoleteApproval() async throws {
        let f = try fixture()
        let set = LaunchSet(name: "Recheck", accountIDs: [f.ids[0]], placeID: 111)
        await f.store.runLaunchSet(set)
        let first = try XCTUnwrap(f.store.launchReview)
        await f.store.recheckLaunchReview(id: first.id)
        let updated = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(first.requestID, updated.requestID)
        XCTAssertNotEqual(first.id, updated.id)
        await f.store.confirmLaunchReview(id: first.id)
        XCTAssertEqual(f.store.launchReview?.id, updated.id)
        await assertNoLaunch(f)
    }

    func testMissingAccountAndUnavailablePlayerBlockConfirmation() async throws {
        let f = try fixture()
        let unknown = UUID()
        let set = LaunchSet(name: "Missing", accountIDs: [f.ids[0], unknown], placeID: 111)
        for error in [RobloxLaunchError.robloxNotInstalled, .robloxUpdateRequired, .robloxUpdateCheckFailed] {
            await f.launcher.setVersionError(error)
            await f.store.runLaunchSet(set)
            let review = try XCTUnwrap(f.store.launchReview)
            XCTAssertNotNil(review.playerIssue)
            XCTAssertTrue(review.readyIDs.isEmpty)
            let missing = try XCTUnwrap(review.rows.first { $0.id == unknown })
            guard case .blocked = missing.status else { return XCTFail("Missing accounts must remain blocked") }
            await f.store.confirmLaunchReview(id: review.id)
            XCTAssertEqual(f.store.launchReview?.id, review.id)
            await f.launcher.setVersionError(nil)
            await f.store.recheckLaunchReview(id: review.id)
            XCTAssertNil(f.store.launchReview?.playerIssue)
            XCTAssertEqual(f.store.launchReview?.readyIDs, [f.ids[0]])
            f.store.cancelLaunchReview(id: review.requestID)
        }
        await assertNoLaunch(f)
    }

    func testRepairRequiresExplicitChoicePerAccountAndInvalidatesEarlierReview() async throws {
        let f = try fixture()
        let saved = await f.store.savePrivateServer(
            name: "Harbor private-choice", link: "https://www.roblox.com/games/111?privateServerLinkCode=private-choice"
        )
        let server = try XCTUnwrap(saved)
        let set = LaunchSet(
            name: "Imported https://www.roblox.com/share?code=hidden-label&type=Server",
            accountIDs: [f.ids[0], f.ids[1]], placeID: 111, needsServerSelection: true
        )
        await f.store.runLaunchSet(set)
        let missing = try XCTUnwrap(f.store.launchReview)
        XCTAssertTrue(missing.readyIDs.isEmpty)
        await f.store.chooseLaunchReviewServer(id: missing.id, accountID: f.ids[0], privateServerID: server.id)
        let first = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(first.readyIDs, [f.ids[0]])
        XCTAssertFalse(String(reflecting: first).contains("private-choice"))
        XCTAssertFalse(String(reflecting: first).contains("hidden-label"))
        await f.store.chooseLaunchReviewServer(id: first.id, accountID: f.ids[1], privateServerID: nil)
        let both = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(both.readyIDs, [f.ids[0], f.ids[1]])
        await f.store.confirmLaunchReview(id: first.id)
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: both.id)
        let launched = await f.launcher.launchesByAccount()
        XCTAssertTrue(launched[f.ids[0]]?.url.absoluteString.contains("RequestPrivateGame") == true)
        XCTAssertTrue(launched[f.ids[1]]?.url.absoluteString.contains("RequestPrivateGame") == false)
    }

    func testPrivateShareChangingGamesRequiresANewConfirmation() async throws {
        let f = try fixture()
        let set = LaunchSet(
            name: "Share", accountIDs: [f.ids[0]], placeID: 111,
            serverStrategy: .privateServerLink("https://www.roblox.com/share?code=review-share&type=Server")
        )
        await f.store.runLaunchSet(set)
        let first = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(first.rows.first?.placeID, 444)
        for marker in ["review-share", "review-private-code", "access-cookie-", "cookie-1"] {
            XCTAssertFalse(String(reflecting: first).contains(marker))
        }
        await f.api.setSharePlaceID(555)
        await f.store.confirmLaunchReview(id: first.id)
        await assertNoLaunch(f)
        let changed = try XCTUnwrap(f.store.launchReview)
        XCTAssertNotEqual(first.id, changed.id)
        XCTAssertEqual(changed.rows.first?.placeID, 555)
        await f.store.confirmLaunchReview(id: changed.id)
        let attempts = await f.launcher.attemptedURLs()
        XCTAssertEqual(attempts.count, 1)
        XCTAssertTrue(attempts.first?.absoluteString.contains("placeId%3D555") == true)
        let resolutions = await f.api.shareResolutionCount()
        XCTAssertEqual(resolutions, 3, "Use the checked destination exactly once per review or confirmation")
    }
}
