import Foundation
import XCTest
@testable import RAMacCore

final class MigrationPreviewTests: XCTestCase {
    private let empty = MetadataArchive(accounts: [], groups: [], experiences: [], launchSets: [])
    private let link = "https://www.roblox.com/games/1?privateServerLinkCode=synthetic"
    private let fileManager = FileManager.default

    private func folder() throws -> URL {
        let url = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    func testImportedLaunchSetGroupsResolveOnlyToSourceMembers() throws {
        let unrelated = ManagedAccount(userID: 1, username: "local", displayName: "Local", groups: ["Team"])
        let matching = ManagedAccount(userID: 2, username: "matching", displayName: "Match")
        var incoming = matching
        incoming.id = UUID()
        incoming.groups = ["team"]
        let added = ManagedAccount(userID: 3, username: "new", displayName: "New", groups: ["Team"])
        let imported = LaunchSet(name: "Imported", accountIDs: [added.id], groupNames: ["TEAM"], placeID: 1)
        let local = LaunchSet(name: "Local", groupNames: ["Team"], placeID: 1)
        let original = MetadataArchive(accounts: [unrelated, matching], groups: [], experiences: [], launchSets: [local])
        let source = MetadataArchive(accounts: [incoming, added], groups: [], experiences: [], launchSets: [imported])
        let preview = try MigrationPreview(source: .data(JSONEncoder().encode(source)), existing: original)
        let result = try preview.result()
        let mapped = try XCTUnwrap(result.launchSets.first { $0.id == imported.id })
        let newID = try XCTUnwrap(result.accounts.first { $0.userID == 3 }?.id)
        XCTAssertEqual(Set(mapped.accountIDs), [matching.id, newID])
        XCTAssertTrue(mapped.groupNames.isEmpty)
        XCTAssertEqual(result.launchSets.first { $0.id == local.id }, local)
    }

    func testGameFieldDropsPrivateLinksDuringPreviewAndExport() throws {
        let accounts = [link, "https://www.roblox.com/share?code=synthetic&type=Server", "123"].enumerated().map {
            ManagedAccount(userID: Int64($0.offset + 1), username: "user", displayName: "Test", savedPlaceID: $0.element)
        }
        let archive = MetadataArchive(accounts: accounts, groups: [], experiences: [], launchSets: [])
        let preview = try MigrationPreview(source: .data(JSONEncoder().encode(archive)), existing: empty)
        XCTAssertEqual(preview.unsupportedServerCount, 2)
        XCTAssertEqual(try preview.result().accounts.map(\.savedPlaceID), ["1", "", "123"])
        for consent in [false, true] {
            let exported = try MetadataArchiveService().exportData(
                accounts: accounts, groups: [], experiences: [], launchSets: [], includePrivateLinks: consent
            )
            XCTAssertFalse(String(decoding: exported, as: UTF8.self).contains("synthetic"))
            XCTAssertEqual(try JSONDecoder().decode(MetadataArchive.self, from: exported).accounts.map(\.savedPlaceID),
                           ["1", "", "123"])
        }
    }

    func testEmptyPreviewDoesNotCreateLegacyDirectory() throws {
        let missing = try folder().appendingPathComponent("missing", isDirectory: true)
        let preview = try MigrationPreview(source: .legacy(missing), existing: empty)
        XCTAssertTrue(preview.isEmpty)
        XCTAssertTrue(try preview.result().accounts.isEmpty)
        XCTAssertFalse(fileManager.fileExists(atPath: missing.path))
    }

    func testLegacyRecoveryDoesNotRewriteSourceOrImportNotesOrSessions() throws {
        let dir = try folder()
        let id = UUID()
        let files = [
            "Accounts.json": Data("broken".utf8),
            "Accounts.backup.json": Data("""
            [{"id":"\(id)","userID":1,"username":"sample","displayName":"Sample",
            "group":"Team","notes":"legacy note","cookie":"synthetic","savedServer":"\(link)"}]
            """.utf8),
            "Groups.json": Data(#"["TEAM","Two"]"#.utf8),
            "Experiences.backup.json": try JSONEncoder().encode([ExperienceRecord(placeID: 123, isFavorite: true)]),
            "LaunchSets.json": try JSONEncoder().encode([
                LaunchSet(name: "Set", accountIDs: [id], placeID: 123, serverStrategy: .privateServerLink(link))
            ]),
            "PrivateServers.json": Data("not part of migration".utf8)
        ]
        for (name, data) in files { try data.write(to: dir.appendingPathComponent(name)) }
        let preview = try MigrationPreview(source: .legacy(dir), existing: empty)
        XCTAssertEqual(preview.recoveredFiles, ["Accounts.backup.json", "Experiences.backup.json"])
        XCTAssertFalse(preview.hasPrivateLinks)
        XCTAssertEqual(preview.unsupportedServerCount, 2)
        let result = try preview.result(includePrivateLinks: true)
        let account = try XCTUnwrap(result.accounts.first)
        XCTAssertEqual(account.groups, ["Team"])
        XCTAssertEqual(account.notes, "")
        XCTAssertEqual(account.savedServer, "")
        XCTAssertNotEqual(account.id, id)
        XCTAssertEqual(result.groups, ["TEAM", "Two"])
        XCTAssertEqual(result.experiences.first?.isFavorite, true)
        XCTAssertEqual(result.launchSets.first?.serverStrategy, .robloxChooses)
        XCTAssertEqual(result.launchSets.first?.needsServerSelection, true)
        XCTAssertEqual(result.launchSets.first?.accountIDs, [account.id])
        XCTAssertEqual(Set(try fileManager.contentsOfDirectory(atPath: dir.path)), Set(files.keys))
        for (name, data) in files { XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(name)), data) }
    }

    func testConflictsKeepCommunityByDefaultAndRemapNewIDsEvenWithUUIDCollision() throws {
        let local = ManagedAccount(userID: 1, username: "a", displayName: "A", alias: "Local", notes: "note",
                                   savedPlaceID: "1", savedServer: link)
        let match = ManagedAccount(userID: 2, username: "b", displayName: "B")
        let changed = ManagedAccount(userID: 1, username: "a", displayName: "A", alias: "Old")
        let same = ManagedAccount(userID: 2, username: "b", displayName: "B")
        let added = ManagedAccount(id: local.id, userID: 3, username: "c", displayName: "C")
        let game = LaunchSetGame(placeID: 6)
        let settings = RobloxLaunchSettings(graphics: .manual, graphicsQuality: 2)
        let set = LaunchSet(
            name: "Team", accountIDs: [changed.id, same.id, added.id], placeID: 5,
            windowArrangement: .custom([WindowLayoutAssignment(
                accountID: same.id, displayID: "test", displayName: "Test",
                displayPixelWidth: 100, displayPixelHeight: 100, region: .left
            )]),
            accountGames: [added.id: game], accountSettings: [changed.id: settings]
        )
        let existing = MetadataArchive(accounts: [local, match], groups: [], experiences: [], launchSets: [])
        let source = MigrationSource.data(try JSONEncoder().encode(MetadataArchive(
            accounts: [changed, same, added], groups: [], experiences: [], launchSets: [set]
        )))
        let preview = try MigrationPreview(source: source, existing: existing)
        XCTAssertEqual(preview.rows.map(\.status), [.conflicting, .matching, .new])
        XCTAssertEqual(preview.rows.first?.changedFields, ["alias"])
        XCTAssertEqual(preview.rows.first?.differences, ["Alias · Local → Old"])
        let result = try preview.result()
        XCTAssertEqual(result.importedAccountCount, 1)
        XCTAssertEqual(result.accounts.first, local)
        let newID = try XCTUnwrap(result.accounts.last?.id)
        XCTAssertNotEqual(newID, added.id)
        var mapped = try XCTUnwrap(result.launchSets.first)
        XCTAssertEqual(Set(mapped.accountIDs), Set([local.id, match.id, newID]))
        XCTAssertEqual(mapped.accountSettings, [local.id: settings])
        XCTAssertEqual(mapped.accountGames, [newID: game])
        guard case .custom(let assignments) = mapped.windowArrangement else { return XCTFail("Missing layout") }
        XCTAssertEqual(assignments.first?.accountID, match.id)

        let replaced = try XCTUnwrap(preview.result(replacingUserIDs: [1]).accounts.first)
        XCTAssertEqual(replaced.alias, "Old")
        XCTAssertEqual(replaced.id, local.id)
        XCTAssertEqual(replaced.savedServer, link)
        XCTAssertEqual(replaced.savedPlaceID, "1")
        XCTAssertEqual(replaced.notes, local.notes)
        mapped.name = "Edited in Community"
        var next = MetadataArchive(accounts: result.accounts, groups: [], experiences: [], launchSets: [mapped])
        for _ in 0..<2 {
            let repeated = try MigrationPreview(source: source, existing: next).result()
            XCTAssertEqual(repeated.accounts, result.accounts)
            XCTAssertEqual(repeated.launchSets, [mapped])
            XCTAssertEqual(repeated.importedAccountCount, 0)
            next.accounts = repeated.accounts
            next.launchSets = repeated.launchSets
        }
    }

    func testBackupLinksRequireConsentAndUnresolvableReferencesAreAlwaysCleared() throws {
        let account = ManagedAccount(userID: 1, username: "a", displayName: "A", savedServer: link)
        let second = ManagedAccount(userID: 2, username: "b", displayName: "B", savedServer: "keychain:private-server:sample")
        let game = LaunchSetGame(placeID: 6, privateServerID: UUID())
        let set = LaunchSet(name: "Team", accountIDs: [account.id], placeID: 5,
                            serverStrategy: .privateServerLink(link), accountGames: [account.id: game])
        let unresolved = LaunchSet(name: "Unknown", placeID: 7, serverStrategy: .privateServerLink(second.savedServer))
        let file = try folder().appendingPathComponent("backup.json")
        try JSONEncoder().encode(MetadataArchive(
            accounts: [account, second], groups: [], experiences: [], launchSets: [set, unresolved]
        )).write(to: file)
        let preview = try MigrationPreview(source: .backup(file), existing: empty)
        XCTAssertTrue(preview.hasPrivateLinks)
        XCTAssertEqual(preview.unsupportedServerCount, 3)
        let redacted = try preview.result()
        XCTAssertTrue(redacted.accounts.allSatisfy { $0.savedServer.isEmpty })
        XCTAssertTrue(redacted.launchSets.allSatisfy { $0.serverStrategy == .robloxChooses })
        XCTAssertTrue(redacted.launchSets.allSatisfy(\.needsServerSelection))
        let allowed = try preview.result(includePrivateLinks: true)
        XCTAssertEqual(allowed.accounts.map(\.savedServer), [link, ""])
        XCTAssertEqual(allowed.launchSets.map(\.serverStrategy), [.privateServerLink(link), .robloxChooses])
        XCTAssertEqual(allowed.launchSets.map(\.needsServerSelection), [false, true])
        let importedGame = try XCTUnwrap(allowed.launchSets.first?.accountGames.values.first)
        XCTAssertNil(importedGame.privateServerID)
        XCTAssertTrue(importedGame.needsServerSelection)
    }

    func testTransferKeepsMissingServerChoicesWithoutLeakingLocalLibraryAndPreservesRepairs() throws {
        let local = ManagedAccount(userID: 12, username: "a", displayName: "A")
        var source = local
        source.id = UUID()
        let other = ManagedAccount(userID: 13, username: "b", displayName: "B")
        let serverID = UUID()
        let set = LaunchSet(
            name: "Weekend", accountIDs: [source.id, other.id], placeID: 1,
            serverStrategy: .privateServerLink(link),
            accountGames: [source.id: LaunchSetGame(placeID: 3, name: "Local label", privateServerID: serverID)]
        )
        let service = MetadataArchiveService()
        for exportLinks in [false, true] {
            let data = try service.exportData(
                accounts: [source, other], groups: [], experiences: [], launchSets: [set], includePrivateLinks: exportLinks
            )
            let text = String(decoding: data, as: UTF8.self)
            XCTAssertFalse(text.contains(serverID.uuidString))
            XCTAssertFalse(text.contains("Local label"))
            XCTAssertEqual(text.contains("synthetic"), exportLinks)
            let preview = try MigrationPreview(
                source: .data(data),
                existing: MetadataArchive(accounts: [local], groups: [], experiences: [], launchSets: [])
            )
            XCTAssertEqual(preview.unsupportedServerCount, exportLinks ? 1 : 2)
            XCTAssertEqual(preview.hasPrivateLinks, exportLinks)
            XCTAssertEqual(try preview.result(includePrivateLinks: true).launchSets.first?.needsServerSelection, !exportLinks)
            let result = try preview.result()
            var imported = try XCTUnwrap(result.launchSets.first)
            XCTAssertTrue(imported.needsServerSelection)
            XCTAssertEqual(imported.accountGames, [local.id: LaunchSetGame(placeID: 3, needsServerSelection: true)])

            let next = try service.exportData(
                accounts: result.accounts, groups: [], experiences: [], launchSets: [imported], includePrivateLinks: true
            )
            let repeated = try MigrationPreview(source: .data(next), existing: empty)
            XCTAssertEqual(repeated.unsupportedServerCount, 2)
            XCTAssertTrue(try XCTUnwrap(repeated.result().launchSets.first).needsServerSelection)

            imported.needsServerSelection = false
            imported.accountGames[local.id] = LaunchSetGame(placeID: 3, privateServerID: UUID())
            let repaired = MetadataArchive(accounts: result.accounts, groups: [], experiences: [], launchSets: [imported])
            let unchanged = try MigrationPreview(source: .data(data), existing: repaired).result()
            XCTAssertEqual(unchanged.launchSets, [imported])
        }
    }

    func testSourceRecheckDetectsChangedBytesAndNewlyCreatedFiles() throws {
        let dir = try folder()
        let backup = dir.appendingPathComponent("backup.json")
        var bytes = try JSONEncoder().encode(empty)
        try bytes.write(to: backup)
        let selected = try MigrationPreview(source: .backup(backup), existing: empty)
        bytes.append(32)
        try bytes.write(to: backup)
        XCTAssertThrowsError(try selected.result()) { XCTAssertEqual($0 as? MigrationError, .sourceChanged) }
        let legacy = try MigrationPreview(source: .legacy(dir), existing: empty)
        try Data("[]".utf8).write(to: dir.appendingPathComponent("Groups.json"))
        XCTAssertThrowsError(try legacy.result()) { XCTAssertEqual($0 as? MigrationError, .sourceChanged) }
    }

    func testConflictingPrivateLinkNeedsBothReplacementAndConsentAndIsHiddenInPreview() throws {
        let current = ManagedAccount(userID: 1, username: "a", displayName: "A")
        var incoming = current
        incoming.savedServer = link
        let existing = MetadataArchive(accounts: [current], groups: [], experiences: [], launchSets: [])
        let data = try MetadataArchiveService().exportData(
            accounts: [incoming], groups: [], experiences: [], launchSets: [], includePrivateLinks: true
        )
        let preview = try MigrationPreview(source: .data(data), existing: existing)
        let row = try XCTUnwrap(preview.rows.first)
        XCTAssertEqual(row.status, .conflicting)
        XCTAssertFalse(row.differences.joined().contains("synthetic"))
        XCTAssertEqual(try preview.result(includePrivateLinks: true).accounts, [current])
        XCTAssertEqual(try preview.result(replacingUserIDs: [1]).accounts, [current])
        XCTAssertEqual(try preview.result(replacingUserIDs: [1], includePrivateLinks: true).accounts, [incoming])
    }

    func testRejectsDuplicateLaunchSetsAndRecoversDuplicateLegacyAccounts() throws {
        let set = LaunchSet(name: "Duplicate", placeID: 1)
        let data = try JSONEncoder().encode(MetadataArchive(
            accounts: [], groups: [], experiences: [], launchSets: [set, set]
        ))
        XCTAssertThrowsError(try MigrationPreview(source: .data(data), existing: empty)) {
            guard case MetadataArchiveService.ArchiveError.duplicateLaunchSet = $0 else {
                return XCTFail("Unexpected error")
            }
        }
        let dir = try folder()
        let account = ManagedAccount(userID: 1, username: "a", displayName: "A")
        let bytes = try JSONEncoder().encode([account, account])
        let primary = dir.appendingPathComponent("Accounts.json")
        try bytes.write(to: primary)
        try JSONEncoder().encode([account]).write(to: dir.appendingPathComponent("Accounts.backup.json"))
        let preview = try MigrationPreview(source: .legacy(dir), existing: empty)
        XCTAssertEqual(preview.recoveredFiles, ["Accounts.backup.json"])
        XCTAssertEqual(try preview.result().accounts.map(\.userID), [1])
        XCTAssertEqual(try Data(contentsOf: primary), bytes)
    }

    func testRejectsSymlinkedProfileAndDirectory() throws {
        let other = try folder()
        let file = other.appendingPathComponent("Accounts.json")
        try JSONEncoder().encode([ManagedAccount(userID: 9, username: "other", displayName: "Other")]).write(to: file)
        let dir = try folder()
        let alias = dir.appendingPathComponent("Alias")
        try fileManager.createSymbolicLink(at: alias, withDestinationURL: other)
        let redirected = dir.appendingPathComponent("Accounts.json")
        try fileManager.createSymbolicLink(at: redirected, withDestinationURL: file)
        for source in [MigrationSource.legacy(dir), .legacy(alias), .backup(redirected)] {
            XCTAssertThrowsError(try MigrationPreview(source: source, existing: empty)) {
                XCTAssertEqual($0 as? MigrationError, .unsafeFile)
            }
        }
    }

    func testDistinguishesCorruptUnreadableAndOversizeFiles() throws {
        let dir = try folder()
        let file = dir.appendingPathComponent("Accounts.json")
        try Data("broken".utf8).write(to: file)
        XCTAssertThrowsError(try MigrationPreview(source: .legacy(dir), existing: empty)) {
            XCTAssertEqual($0 as? MigrationError, .corrupt)
        }
        if geteuid() != 0 {
            try fileManager.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
            XCTAssertThrowsError(try MigrationPreview(source: .legacy(dir), existing: empty)) {
                XCTAssertEqual($0 as? MigrationError, .unreadable)
            }
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(MetadataArchiveService.maximumArchiveBytes) + 1)
        try handle.close()
        XCTAssertThrowsError(try MigrationPreview(source: .legacy(dir), existing: empty)) {
            guard case MetadataArchiveService.ArchiveError.tooLarge = $0 else { return XCTFail("Unexpected error") }
        }
    }
}
