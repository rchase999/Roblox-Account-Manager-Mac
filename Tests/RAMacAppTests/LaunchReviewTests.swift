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
        let initialSession: [SessionLaunch]
    }

    private let jobID = "11111111-2222-3333-4444-555555555555"

    private func publicSession(_ ids: [UUID]) -> [SessionLaunch] {
        ids.prefix(2).map {
            SessionLaunch(accountID: $0, placeID: 111, publicJobID: jobID, usesPrivateServer: false, settings: .unchanged)
        }
    }

    private func fixture(session: ([UUID]) -> [SessionLaunch] = { _ in [] }) throws -> Fixture {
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
        let ids = accounts.map(\.id)
        let initialSession = session(ids)
        if !initialSession.isEmpty {
            try JSONFileRepository<SessionLaunch>(fileName: "LastSession.json", dataDirectory: directory).save(initialSession)
        }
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
        return Fixture(store: store, api: api, launcher: launcher, placer: placer, ids: ids, initialSession: initialSession)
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
        XCTAssertEqual(f.store.lastSession, f.initialSession, file: file, line: line)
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

    func testPublicCapacityLossDuringConfirmationOnlyMovesExcessAccountsAfterApproval() async throws {
        let f = try fixture(session: publicSession)
        let ids: Set = [f.ids[0], f.ids[1]]
        await f.store.resumeLastSession(accountIDs: ids, useAnotherPublicServer: true)
        let original = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(original.readyIDs, ids)
        XCTAssertEqual(Set(original.rows.map(\.serverLabel)).count, 1)

        await f.api.setPublicListing(.spaces(1))
        await f.store.confirmLaunchReview(id: original.id)
        let reduced = try XCTUnwrap(f.store.launchReview)
        XCTAssertNotEqual(reduced.id, original.id)
        XCTAssertEqual(reduced.readyIDs, ids)
        XCTAssertEqual(reduced.rows.first?.serverLabel, original.rows.first?.serverLabel)
        XCTAssertNotEqual(reduced.rows.last?.serverLabel, original.rows.last?.serverLabel)
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: reduced.id)
        let launches = await f.launcher.launchesByAccount()
        XCTAssertEqual(Set(launches.keys), ids)
        XCTAssertTrue(launches[f.ids[0]]?.url.absoluteString.contains(jobID) == true)
        XCTAssertTrue(launches[f.ids[1]]?.url.absoluteString.contains(jobID) == false)
        XCTAssertTrue(launches[f.ids[1]]?.url.absoluteString.contains("placeId%3D111") == true)
    }

    func testStrictResumeRechecksCapacityAndFullServerNeedsExplicitFallback() async throws {
        let f = try fixture(session: publicSession)
        let ids: Set = [f.ids[0], f.ids[1]]
        await f.store.resumeLastSession(accountIDs: ids)
        let first = try XCTUnwrap(f.store.launchReview)
        await f.api.setPublicListing(.spaces(1))
        await f.store.confirmLaunchReview(id: first.id)
        let one = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(one.readyIDs, [f.ids[0]])
        await f.api.setPublicListing(.spaces(0))
        await f.store.confirmLaunchReview(id: one.id)
        let full = try XCTUnwrap(f.store.launchReview)
        XCTAssertTrue(full.readyIDs.isEmpty)
        await f.store.confirmLaunchReview(id: full.id)
        f.store.cancelLaunchReview(id: full.id)

        await f.store.resumeLastSession(accountIDs: ids, useAnotherPublicServer: true)
        let fallback = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(fallback.readyIDs, ids)
        XCTAssertNotEqual(fallback.rows.map(\.serverLabel), full.rows.map(\.serverLabel))
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: fallback.id)
        let launches = await f.launcher.attemptedURLs()
        XCTAssertEqual(launches.count, 2)
        XCTAssertTrue(launches.allSatisfy { !$0.absoluteString.contains(jobID) })
    }

    func testIncompleteOrFailedListingNeverAuthorizesPublicFallback() async throws {
        let f = try fixture(session: publicSession)
        let ids: Set = [f.ids[0], f.ids[1]]
        for listing in [BatchMockAPI.PublicListing.offline, .paused, .incomplete] {
            await f.api.setPublicListing(listing)
            await f.store.resumeLastSession(accountIDs: ids, useAnotherPublicServer: true)
            let review = try XCTUnwrap(f.store.launchReview)
            XCTAssertTrue(review.readyIDs.isEmpty)
            for row in review.rows {
                guard case .blocked(let reason) = row.status else { return XCTFail("Unverified server must block") }
                XCTAssertTrue(reason.localizedCaseInsensitiveContains("recheck"))
                XCTAssertFalse(row.canChooseServer)
            }
            await f.store.confirmLaunchReview(id: review.id)
            f.store.cancelLaunchReview(id: review.id)
        }
        await f.api.setPublicListing(.spaces(2))
        await f.store.resumeLastSession(accountIDs: ids, useAnotherPublicServer: true)
        let ready = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(ready.readyIDs, ids)
        await f.api.setPublicListing(.offline)
        await f.store.confirmLaunchReview(id: ready.id)
        let offline = try XCTUnwrap(f.store.launchReview)
        XCTAssertTrue(offline.readyIDs.isEmpty)
        await f.api.setPublicListing(.spaces(2))
        await f.store.recheckLaunchReview(id: offline.id)
        XCTAssertEqual(f.store.launchReview?.readyIDs, ids)
        await assertNoLaunch(f)
    }

    func testMissingPrivateSessionCannotUsePublicFallbackAndSurvivesPartialResume() async throws {
        let f = try fixture { ids in
            [SessionLaunch(accountID: ids[0], placeID: 111, publicJobID: nil, usesPrivateServer: true, settings: .unchanged),
             SessionLaunch(accountID: ids[1], placeID: 222, publicJobID: nil, usesPrivateServer: false, settings: .unchanged)]
        }
        await f.store.resumeLastSession(accountIDs: Set(f.ids), useAnotherPublicServer: true)
        let review = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(review.readyIDs, [f.ids[1]])
        let blocked = try XCTUnwrap(review.rows.first { $0.id == f.ids[0] })
        XCTAssertTrue(blocked.canChooseServer)
        guard case .blocked = blocked.status else { return XCTFail("Missing private server must block") }
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: review.id)
        let starts = await f.launcher.orderedAttemptedAccountIDs()
        XCTAssertEqual(starts, [f.ids[1]])
        XCTAssertTrue(f.store.lastSession.contains(f.initialSession[0]))
        guard case .skipped = f.store.lastBatchResults[f.ids[0]] else { return XCTFail("Missing skipped row") }
        XCTAssertFalse(f.store.canRetryLastBatch)
    }

    func testPrivateAccessRevokedDuringConfirmationRequiresFreshApproval() async throws {
        let f = try fixture()
        let set = LaunchSet(
            name: "Friends", accountIDs: [f.ids[0], f.ids[1]], placeID: 111,
            serverStrategy: .privateServerLink("https://www.roblox.com/games/111?privateServerLinkCode=redacted-code")
        )
        await f.store.runLaunchSet(set)
        let original = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(original.readyIDs, [f.ids[0], f.ids[1]])
        await f.api.denyPrivateAccess(userID: 2)
        await f.store.confirmLaunchReview(id: original.id)
        let revoked = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(revoked.readyIDs, [f.ids[0]])
        XCTAssertFalse(String(reflecting: revoked).contains("redacted-code"))
        await f.store.confirmLaunchReview(id: original.id)
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: revoked.id)
        let starts = await f.launcher.orderedAttemptedAccountIDs()
        XCTAssertEqual(starts, [f.ids[0]])
        guard case .skipped = f.store.lastBatchResults[f.ids[1]] else { return XCTFail("Expected skipped private row") }
    }

    func testPartialLaunchAndUpdateRetryReviewOnlyFailedAccountsAndKeepEarlierResults() async throws {
        for error in [RobloxLaunchError.openFailed, .robloxUpdateRequired] {
            let f = try fixture()
            let failed = f.ids[0], started = f.ids[1], blocked = f.ids[2], playing = f.ids[3]
            let settings = RobloxLaunchSettings(graphics: .manual, graphicsQuality: 3)
            let quieter = RobloxLaunchSettings(overridesVolume: true, volume: 0)
            let game = LaunchSetGame(placeID: 222)
            let arrangement: WindowArrangementPolicy = error == .openFailed ? .savedPlacements : .unchanged
            let set = LaunchSet(
                name: "Partial", accountIDs: f.ids, placeID: 111,
                launchSettings: settings, windowArrangement: arrangement,
                accountGames: [failed: game, blocked: LaunchSetGame(placeID: 111, needsServerSelection: true)],
                accountSettings: [failed: quieter]
            )
            f.store.batchAccountGames = [started: LaunchSetGame(placeID: 999)]
            f.store.batchAccountSettings = [started: quieter]
            f.store.batchLaunchSettingsOverride = .unchanged
            f.store.batchWindowArrangement = .custom([])
            await f.launcher.simulateRunning(accountID: playing)
            await f.launcher.failNextLaunch(for: failed, with: error)
            await f.store.runLaunchSet(set)
            let first = try XCTUnwrap(f.store.launchReview)
            XCTAssertEqual(first.readyIDs, [failed, started])
            await f.store.confirmLaunchReview(id: first.id)
            XCTAssertEqual(f.store.batchSelectedIDs, [failed])
            XCTAssertEqual(f.store.batchAccountGames, [failed: game])
            XCTAssertEqual(f.store.batchAccountSettings, [failed: quieter])
            XCTAssertEqual(f.store.batchLaunchSettingsOverride, settings)
            let saved = f.store.windowLayout.savedAssignments(for: [failed])
            XCTAssertEqual(f.store.batchWindowArrangement, arrangement.usesSavedPlacements ? .custom(saved) : .unchanged)
            XCTAssertEqual(f.store.lastBatchResults[started], .started)
            XCTAssertNotNil(f.store.lastBatchResults[failed]?.errorMessage)
            guard case .skipped = f.store.lastBatchResults[blocked],
                  case .skipped = f.store.lastBatchResults[playing] else { return XCTFail("Skipped rows missing") }

            let requestID = UUID()
            if error == .robloxUpdateRequired {
                XCTAssertNotNil(f.store.robloxUpdateRecovery)
                await f.store.checkRobloxUpdate()
                XCTAssertEqual(f.store.robloxUpdateRecovery, .ready)
                await f.store.retryAfterRobloxUpdate(requestID: requestID)
            } else {
                XCTAssertTrue(f.store.canRetryLastBatch)
                await f.store.retryLastBatch(requestID: requestID)
            }
            let retry = try XCTUnwrap(f.store.launchReview)
            XCTAssertEqual(retry.requestID, requestID)
            XCTAssertEqual(retry.rows.map(\.id), [failed])
            XCTAssertEqual(retry.rows.first?.placeID, 222)
            XCTAssertEqual(retry.rows.first?.settings, quieter)
            let before = await f.launcher.orderedAttemptedAccountIDs()
            XCTAssertEqual(before.count, 2)
            XCTAssertEqual(Set(before), [failed, started])
            await f.store.confirmLaunchReview(id: retry.id)
            let after = await f.launcher.orderedAttemptedAccountIDs()
            XCTAssertEqual(after, before + [failed])
            XCTAssertEqual(f.store.lastBatchResults[failed], .started)
            XCTAssertEqual(f.store.lastBatchResults[started], .started)
            guard case .skipped = f.store.lastBatchResults[blocked],
                  case .skipped = f.store.lastBatchResults[playing] else { return XCTFail("Retry hid skipped accounts") }
            XCTAssertFalse(f.store.canRetryLastBatch)
            XCTAssertEqual(Set(f.store.lastSession.map(\.accountID)), [failed, started])
            let updater = await f.launcher.versionRequests()
            XCTAssertFalse(updater.contains(true))
        }
    }

    func testResumedRetryRechecksFailedPublicServerWithoutReusingFallbackConsent() async throws {
        let f = try fixture(session: publicSession)
        let failed = f.ids[0], started = f.ids[1]
        await f.launcher.failNextLaunch(for: failed, with: .openFailed)
        await f.store.resumeLastSession(accountIDs: [failed, started], useAnotherPublicServer: true)
        let first = try XCTUnwrap(f.store.launchReview)
        await f.store.confirmLaunchReview(id: first.id)
        XCTAssertTrue(f.store.canRetryLastBatch)
        await f.api.setPublicListing(.spaces(0))
        await f.store.retryLastBatch()
        let full = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(full.rows.map(\.id), [failed])
        XCTAssertTrue(full.readyIDs.isEmpty)
        await f.store.chooseLaunchReviewServer(id: full.id, accountID: failed, privateServerID: nil)
        let changed = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(changed.readyIDs, [failed])
        let before = await f.launcher.orderedAttemptedAccountIDs()
        XCTAssertEqual(before.count, 2)
        await f.store.confirmLaunchReview(id: changed.id)
        let starts = await f.launcher.orderedAttemptedAccountIDs()
        XCTAssertEqual(starts, before + [failed])
        let launches = await f.launcher.launchesByAccount()
        XCTAssertTrue(launches[failed]?.url.absoluteString.contains(jobID) == false)
        XCTAssertTrue(launches[started]?.url.absoluteString.contains(jobID) == true)
        XCTAssertEqual(Set(f.store.lastSession.map(\.accountID)), [failed, started])
    }

    func testEditsAndDeletionsInvalidateApprovalBeforeItCanLaunch() async throws {
        let f = try fixture()
        let account = try XCTUnwrap(f.store.accounts.first)
        let link = "https://www.roblox.com/games/111?privateServerLinkCode=old-server"
        let saved = await f.store.savePrivateServer(name: "Saved", link: link)
        let server = try XCTUnwrap(saved)
        var set = LaunchSet(
            name: "Mutable", groupNames: ["Crew"], placeID: 111,
            accountGames: [account.id: LaunchSetGame(placeID: 111, privateServerID: server.id)]
        )
        XCTAssertTrue(f.store.saveLaunchSet(set))
        func checkInvalidation(_ action: () async -> Void, line: UInt = #line) async throws {
            await f.store.runLaunchSet(set)
            let review = try XCTUnwrap(f.store.launchReview, line: line)
            XCTAssertFalse(review.readyIDs.isEmpty, line: line)
            await action()
            XCTAssertNil(f.store.launchReviewRequestID, line: line)
            await f.store.confirmLaunchReview(id: review.id)
            await assertNoLaunch(f, line: line)
        }
        try await checkInvalidation {
            let renamed = await f.store.savePrivateServer(name: "Renamed", link: link)
            XCTAssertEqual(renamed?.id, server.id)
        }
        try await checkInvalidation { f.store.removePrivateServer(server) }
        await f.store.runLaunchSet(set)
        let deleted = try XCTUnwrap(f.store.launchReview)
        XCTAssertFalse(deleted.readyIDs.contains(account.id))
        XCTAssertTrue(deleted.rows.first { $0.id == account.id }?.canChooseServer == true)
        f.store.cancelLaunchReview(id: deleted.id)
        try await checkInvalidation {
            set.placeID = 222
            set.accountGames = [:]
            XCTAssertTrue(f.store.saveLaunchSet(set))
        }
        try await checkInvalidation {
            let replaced = await f.store.replaceSession("cookie-01", for: account)
            XCTAssertTrue(replaced)
        }
        try await checkInvalidation { f.store.launchSettings = RobloxLaunchSettings(graphics: .manual, graphicsQuality: 2) }
        try await checkInvalidation { f.store.selectedID = f.ids[1] }
        try await checkInvalidation { f.store.setMembership(of: f.store.accounts[1], in: "Crew", isMember: false) }
        try await checkInvalidation { f.store.remove(f.store.accounts[2]) }
        try await checkInvalidation { f.store.removeLaunchSet(set) }
        try await checkInvalidation { f.store.deleteGroup("Crew") }
    }

    func testLayoutChangeRequiresAnotherApprovalAndUsesUpdatedPlacement() async throws {
        let f = try fixture()
        let set = LaunchSet(name: "Layout", accountIDs: [f.ids[0]], placeID: 111)
        await f.store.runLaunchSet(set)
        let first = try XCTUnwrap(f.store.launchReview)
        f.store.windowLayout.assign(accountID: f.ids[0], to: batchTestDisplay, region: .right)
        await f.store.confirmLaunchReview(id: first.id)
        let changed = try XCTUnwrap(f.store.launchReview)
        XCTAssertNotEqual(first.id, changed.id)
        XCTAssertNotEqual(first.rows.first?.placementLabel, changed.rows.first?.placementLabel)
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: changed.id)
        let placements = await f.placer.recordedRequests()
        XCTAssertEqual(placements.count, 1)
        XCTAssertEqual(placements.first?.request.region, .right)
    }

    func testClientStartingDuringConfirmationStaysRunningAndNeedsNewApprovalForOthers() async throws {
        let f = try fixture()
        let set = LaunchSet(name: "Starting", accountIDs: [f.ids[0], f.ids[1]], placeID: 111)
        await f.store.runLaunchSet(set)
        let first = try XCTUnwrap(f.store.launchReview)
        let checking = expectation(description: "Second Player check")
        await f.launcher.pauseNextVersionCheck { checking.fulfill() }
        let confirmation = Task { await f.store.confirmLaunchReview(id: first.id) }
        await fulfillment(of: [checking], timeout: 2)
        await f.launcher.simulateRunning(accountID: f.ids[1])
        await f.launcher.resumeVersionCheck()
        await confirmation.value

        let changed = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(changed.readyIDs, [f.ids[0]])
        XCTAssertEqual(changed.rows.first { $0.id == f.ids[1] }?.status, .running)
        await assertNoLaunch(f)
        await f.store.confirmLaunchReview(id: changed.id)
        let starts = await f.launcher.orderedAttemptedAccountIDs()
        XCTAssertEqual(starts, [f.ids[0]])
        XCTAssertEqual(f.store.runningAccountIDs, [f.ids[0], f.ids[1]])
    }

    func testCancelledConfirmationCannotReviveOrConsumeAnotherReview() async throws {
        let f = try fixture()
        let set = LaunchSet(name: "Cancelled", accountIDs: [f.ids[0]], placeID: 111)
        await f.store.runLaunchSet(set)
        let original = try XCTUnwrap(f.store.launchReview)
        let checking = expectation(description: "Refreshing running clients")
        await f.launcher.pauseNextRunningRefresh { checking.fulfill() }
        let pending = Task { await f.store.confirmLaunchReview(id: original.id) }
        await fulfillment(of: [checking], timeout: 2)
        f.store.cancelLaunchReview(id: original.requestID)
        let replacement = LaunchSet(name: "New request", accountIDs: [f.ids[1]], placeID: 222)
        await f.store.runLaunchSet(replacement)
        await f.launcher.resumeRunningRefresh()
        await pending.value

        let active = try XCTUnwrap(f.store.launchReview)
        XCTAssertNotEqual(active.requestID, original.requestID)
        XCTAssertEqual(active.readyIDs, [f.ids[1]])
        await f.store.confirmLaunchReview(id: original.id)
        f.store.cancelLaunchReview(id: original.requestID)
        XCTAssertEqual(f.store.launchReview?.id, active.id)
        await assertNoLaunch(f)
    }

    func testLegacyPrivateServerNameNeverBecomesTheReviewGameName() async throws {
        let f = try fixture()
        let code = "legacyPrivateCode654321"
        let saved = await f.store.savePrivateServer(
            name: code, link: "https://www.roblox.com/games/222?privateServerLinkCode=\(code)"
        )
        let server = try XCTUnwrap(saved)
        // v1.5 copied the server label into the game name when choosing a private server.
        let game = LaunchSetGame(placeID: 222, name: server.name, privateServerID: server.id)
        let imported = LaunchSetGame(placeID: 222, name: server.name, needsServerSelection: true)
        let set = LaunchSet(
            name: "Legacy", accountIDs: [f.ids[0], f.ids[1]], placeID: 111,
            accountGames: [f.ids[0]: game, f.ids[1]: imported]
        )
        await f.store.runLaunchSet(set)
        let review = try XCTUnwrap(f.store.launchReview)
        let row = try XCTUnwrap(review.rows.first { $0.id == f.ids[0] })
        XCTAssertEqual(row.placeID, 222)
        XCTAssertEqual(row.status, .ready)
        XCTAssertNil(row.gameName)
        let marker = try XCTUnwrap(review.rows.first { $0.id == f.ids[1] })
        XCTAssertTrue(marker.canChooseServer)
        XCTAssertNil(marker.gameName)
        XCTAssertFalse(String(reflecting: review).contains(code))
        f.store.cancelLaunchReview(id: review.id)
        f.store.removePrivateServer(server)
        await f.store.runLaunchSet(set)
        let missing = try XCTUnwrap(f.store.launchReview)
        XCTAssertNil(missing.rows.first?.gameName)
        XCTAssertFalse(String(reflecting: missing).contains(code))
        for var override in [game, imported] {
            override.choosePublicServer()
            XCTAssertNil(override.name)
            XCTAssertNil(override.privateServerID)
            XCTAssertFalse(override.needsServerSelection)
        }
        await assertNoLaunch(f)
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
        await f.api.setShareLinkCode("same-game-new-room")
        await f.store.confirmLaunchReview(id: changed.id)
        await assertNoLaunch(f)
        let newRoom = try XCTUnwrap(f.store.launchReview)
        XCTAssertEqual(newRoom.rows, changed.rows)
        XCTAssertNotEqual(newRoom.id, changed.id)
        XCTAssertNotNil(newRoom.notice)
        XCTAssertFalse(String(reflecting: newRoom).contains("same-game-new-room"))
        await f.store.confirmLaunchReview(id: newRoom.id)
        let attempts = await f.launcher.attemptedURLs()
        XCTAssertEqual(attempts.count, 1)
        XCTAssertTrue(attempts.first?.absoluteString.contains("placeId%3D555") == true)
        let resolutions = await f.api.shareResolutionCount()
        XCTAssertEqual(resolutions, 4, "Use the checked destination exactly once per review or confirmation")
    }
}
