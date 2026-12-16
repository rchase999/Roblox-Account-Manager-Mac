import Foundation
import XCTest
@testable import RAMacCore

final class MetadataImportTransactionTests: XCTestCase {
    private typealias Transaction = MetadataImportTransaction

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func archive(_ id: Int64) -> MetadataArchive {
        let account = ManagedAccount(userID: id, username: "fixture", displayName: "Test", groups: ["Fixture"])
        return MetadataArchive(
            accounts: [account], groups: ["Fixture", "Group \(id)"], experiences: [ExperienceRecord(placeID: id)],
            launchSets: [LaunchSet(name: "Fixture \(id)", accountIDs: [account.id], placeID: id)]
        )
    }

    private func snapshot(_ directory: URL) throws -> [String: Data] {
        var files = [String: Data]()
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            files[file.lastPathComponent] = try Data(contentsOf: file)
        }
        return files
    }

    private func simulateRestart(_ from: URL) throws -> URL {
        let copy = try directory().appendingPathComponent("restart")
        try FileManager.default.copyItem(at: from, to: copy)
        return copy
    }

    func testEachFailedReplacementRollsBackAndRestartRestoresOriginalBytes() throws {
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        let local = archive(2)
        for original in [archive(1), local] {
            try tx.commit(expected: tx.revision(), archive: original) { _ in }
        }
        let original = try snapshot(root)
        XCTAssertEqual(original.count, 8)
        let expected = try tx.revision(matching: local)
        for failure in 1...8 {
            var step = 0
            var interrupted: URL?
            XCTAssertThrowsError(try tx.commit(expected: expected, archive: archive(3)) { _ in
                step += 1
                if step == failure {
                    interrupted = try self.simulateRestart(root)
                    throw FixtureError.failed
                }
            }) { XCTAssertTrue($0 is FixtureError) }
            XCTAssertEqual(step, failure)
            XCTAssertEqual(try snapshot(root), original)
            let copy = try XCTUnwrap(interrupted)
            let restart = Transaction(dataDirectory: copy)
            XCTAssertThrowsError(try restart.revision())
            try restart.recover()
            try restart.recover()
            XCTAssertEqual(try snapshot(copy), original)
        }
    }

    func testFirstImportRollbackRemovesNewFilesAndLeavesOtherUserAlone() throws {
        let parent = try directory()
        let root = parent.appendingPathComponent("first")
        let tx = Transaction(dataDirectory: root)
        try tx.recover()
        let expected = try tx.revision()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        let other = parent.appendingPathComponent("second")
        let otherTx = Transaction(dataDirectory: other)
        try otherTx.commit(expected: otherTx.revision(), archive: archive(2)) { _ in }
        let untouched = try snapshot(other)
        for failure in 1...4 {
            var step = 0
            XCTAssertThrowsError(try tx.commit(expected: expected, archive: archive(1)) { _ in
                step += 1
                if step == failure { throw FixtureError.failed }
            })
            XCTAssertEqual(step, failure)
            XCTAssertEqual(try snapshot(root), [:])
        }
        XCTAssertEqual(try snapshot(other), untouched)
    }

    func testRejectsStaleMemoryChangedBackupsAndOverlappingImports() throws {
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        let local = archive(1)
        let initial = try tx.revision()
        try tx.commit(expected: initial, archive: local) { _ in
            let concurrent = Transaction(dataDirectory: root)
            XCTAssertThrowsError(try concurrent.commit(expected: initial, archive: local) { _ in }) {
                guard case Transaction.ImportError.busy = $0 else { return XCTFail("Expected the directory lock") }
            }
        }
        XCTAssertThrowsError(try tx.revision(matching: archive(2)))
        var withNote = local
        withNote.accounts[0].notes = "Keychain only"
        let expected = try tx.revision(matching: withNote)
        try Data("[]".utf8).write(to: root.appendingPathComponent("LaunchSets.backup.json"))
        let edited = try snapshot(root)
        XCTAssertThrowsError(try tx.commit(expected: expected, archive: archive(2)) { _ in })
        XCTAssertEqual(try snapshot(root), edited)
    }

    func testLegacyAccountWithoutCreationDateMatchesButActualDateEditsAreDetected() throws {
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        let repository = AccountRepository(dataDirectory: root)
        let file = root.appendingPathComponent("Accounts.json")
        let old = """
        [{"id":"\(UUID().uuidString)","userID":13,"username":"fixture","displayName":"Test","group":"Old"}]
        """
        try Data(old.utf8).write(to: file)
        let loaded = MetadataArchive(accounts: try repository.load(), groups: ["Old"], experiences: [], launchSets: [])
        let expected = try tx.revision(matching: loaded)
        try tx.commit(expected: expected, archive: loaded) { _ in }
        XCTAssertEqual(try repository.load(), loaded.accounts)
        var edited = loaded.accounts
        edited[0].createdAt = Date(timeIntervalSince1970: 42)
        try repository.save(edited)
        XCTAssertThrowsError(try tx.revision(matching: loaded))
    }

    func testRejectsSymlinkedDirectoryFileAndStaging() throws {
        let parent = try directory()
        let other = try directory()
        let linked = parent.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: other)
        XCTAssertThrowsError(try Transaction(dataDirectory: linked).recover())
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        let expected = try tx.revision()
        for name in ["Accounts.json", "Experiences.backup.json", ".metadata-import"] {
            let link = root.appendingPathComponent(name)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            XCTAssertThrowsError(try tx.commit(expected: expected, archive: archive(1)) { _ in })
            try FileManager.default.removeItem(at: link)
        }
        XCTAssertEqual(try snapshot(other), [:])
    }

    func testLegacyPrivateBackupNeverEntersStaging() throws {
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        let original = archive(1)
        try tx.commit(expected: tx.revision(), archive: original) { _ in }
        var legacy = original.accounts
        legacy[0].savedServer = "https://www.roblox.com/games/1?privateServerLinkCode=synthetic"
        try JSONEncoder().encode(legacy).write(to: root.appendingPathComponent("Accounts.backup.json"))
        let existing = try snapshot(root)
        XCTAssertThrowsError(try tx.commit(expected: tx.revision(), archive: archive(2)) { _ in
            XCTFail("Unredacted data was staged")
        })
        XCTAssertEqual(try snapshot(root), existing)
    }

    func testRecoveryRefusesToOverwriteEditsMadeAfterInterruption() throws {
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        try tx.commit(expected: tx.revision(), archive: archive(1)) { _ in }
        var copy: URL?
        XCTAssertThrowsError(try tx.commit(expected: tx.revision(), archive: archive(2)) { name in
            if name == "Groups.json" {
                copy = try self.simulateRestart(root)
                throw FixtureError.failed
            }
        })
        let interrupted = try XCTUnwrap(copy)
        let edited = try JSONEncoder().encode(["Another edit"])
        let groups = interrupted.appendingPathComponent("Groups.json")
        try edited.write(to: groups)
        let restart = Transaction(dataDirectory: interrupted)
        XCTAssertThrowsError(try restart.recover())
        XCTAssertEqual(try Data(contentsOf: groups), edited)
        XCTAssertThrowsError(try restart.revision())
    }

    func testVaultFailureRollsBackAndReceiptAllowsRestartAfterSuccessfulSave() throws {
        let root = try directory()
        let tx = Transaction(dataDirectory: root)
        let vault = FixtureVault()
        let local = archive(1)
        try tx.commit(expected: tx.revision(), archive: local) { _ in }
        let original = try snapshot(root)
        let expected = try tx.revision(matching: local)
        let link = "https://www.roblox.com/games/1?privateServerLinkCode=synthetic"
        var update = archive(2)
        update.launchSets[0].needsServerSelection = true
        update.launchSets[0].accountGames[update.accounts[0].id] = LaunchSetGame(placeID: 3, needsServerSelection: true)
        update.accounts[0].savedServer = link
        XCTAssertThrowsError(try tx.commit(expected: expected, archive: update) { _ in })
        let key = "private-server:account:" + update.accounts[0].id.uuidString
        update.accounts[0].savedServer = "keychain:" + key
        update.accounts[0].notes = "synthetic note"
        vault.onSave = { throw FixtureError.failed }
        XCTAssertThrowsError(try tx.commit(expected: expected, archive: update, vault: vault, capabilities: [key: link]) { _ in })
        XCTAssertEqual(try snapshot(root), original)

        var interrupted: URL?
        vault.onSave = { interrupted = try self.simulateRestart(root) }
        try tx.commit(expected: expected, archive: update, vault: vault, capabilities: [key: link]) { _ in }
        let copy = try XCTUnwrap(interrupted)
        let stage = copy.appendingPathComponent(".metadata-import")
        let permissions = try FileManager.default.attributesOfItem(atPath: stage.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o700)
        for data in try snapshot(stage).values {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("synthetic"))
        }
        XCTAssertEqual(vault.links[key], link)
        let restart = Transaction(dataDirectory: copy)
        XCTAssertThrowsError(try restart.recover())
        let beforeSave = try simulateRestart(copy)
        try Transaction(dataDirectory: beforeSave).recover(vault: FixtureVault())
        XCTAssertEqual(try snapshot(beforeSave), original)
        try restart.recover(vault: vault)
        XCTAssertEqual(try snapshot(copy), try snapshot(root))
        XCTAssertNoThrow(try restart.revision(matching: update))
        let stored = try LaunchSetRepository(fileName: "LaunchSets.json", dataDirectory: copy).load()
        XCTAssertEqual(stored, update.launchSets)
    }

    private enum FixtureError: Error { case failed }
    private final class FixtureVault: SecretVault, @unchecked Sendable {
        var links: [String: String] = [:]
        var onSave: (() throws -> Void)?

        func savePrivateServerCapabilities(_ capabilities: [String: String]) throws {
            try onSave?()
            links = capabilities
        }
        func readPrivateServerCapabilities() throws -> [String: String] { links }
        func save(_ secret: String, for accountID: UUID) throws { XCTFail("Unexpected session write") }
        func read(for accountID: UUID) throws -> String? { XCTFail("Unexpected session read"); return nil }
        func delete(for accountID: UUID) throws { XCTFail("Unexpected session removal") }
    }
}
