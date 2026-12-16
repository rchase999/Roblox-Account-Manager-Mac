import Foundation
import XCTest
@testable import RAMacApp
@testable import RAMacCore

@MainActor
final class AccountStoreImportTests: XCTestCase {
    private func repository() -> AccountRepository {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-import-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return AccountRepository(dataDirectory: directory)
    }

    private func makeStore(_ repository: AccountRepository, vault: MemoryVault = MemoryVault()) -> AccountStore {
        AccountStore(
            repository: repository, vault: vault, api: BatchMockAPI(),
            launcher: BatchMockLauncher(failingAccountID: nil),
            windowLayout: WindowLayoutController(repository: AppSmokeTestStorage())
        )
    }

    private func backup(_ records: [ManagedAccount]) throws -> MigrationSource {
        .data(try MetadataArchiveService().exportData(
            accounts: records, groups: [], experiences: [], launchSets: [], includePrivateLinks: true
        ))
    }

    func testCancelRepeatAndReplacePreserveLocalIdentityNoteAndSession() async throws {
        let old = repository()
        let destination = repository()
        let vault = MemoryVault()
        let local = ManagedAccount(userID: 11, username: "demo", displayName: "Demo", alias: "Local")
        let incoming = ManagedAccount(userID: 11, username: "demo", displayName: "Demo", alias: "Incoming")
        let extra = ManagedAccount(userID: 12, username: "new", displayName: "New")
        try destination.save([local])
        try vault.saveNote("local note", for: local.id)
        try vault.save("local session", for: local.id)
        try vault.save("orphaned session", for: extra.id)
        try old.save([incoming, extra])
        let file = old.dataDirectory.appendingPathComponent("Accounts.json")
        let original = try Data(contentsOf: file)
        let store = makeStore(destination, vault: vault)
        let source = MigrationSource.legacy(old.dataDirectory)

        _ = try await store.previewImport(from: source)
        XCTAssertEqual(try destination.load(), [local])
        let first = try await store.previewImport(from: source)
        let added = try await store.importMetadata(first)
        XCTAssertEqual(added, 1)
        XCTAssertEqual(store.accounts.first?.alias, "Local")
        let newID = try XCTUnwrap(store.accounts.last?.id)
        XCTAssertNotEqual(newID, extra.id)
        XCTAssertNil(try vault.read(for: newID))
        XCTAssertEqual(store.lastImportedAccountIDs, [newID])
        XCTAssertEqual(store.importedAccountsNeedingAttention.map(\.id), [newID])
        XCTAssertEqual(store.accountHealth[newID], .unchecked)
        await store.checkAccounts(store.lastImportedAccountIDs)
        XCTAssertEqual(store.accountHealth[newID], .signedOut)
        XCTAssertEqual(store.accountHealth[local.id], .unchecked)

        let profile = try XCTUnwrap(store.accounts.last)
        let wrong = await store.replaceSession("cookie-11", for: profile)
        XCTAssertFalse(wrong)
        XCTAssertNil(try vault.read(for: newID))
        XCTAssertEqual(store.accountHealth[newID], .wrongAccount(actualUserID: 11))
        XCTAssertEqual(store.importedAccountsNeedingAttention.map(\.id), [newID])
        let signedIn = await store.replaceSession("cookie-12", for: profile)
        XCTAssertTrue(signedIn)
        XCTAssertEqual(try vault.read(for: newID), "cookie-12")
        XCTAssertTrue(store.importedAccountsNeedingAttention.isEmpty)

        let again = try await store.previewImport(from: source)
        let repeated = try await store.importMetadata(again, replacingUserIDs: [11])
        XCTAssertEqual(repeated, 0)
        XCTAssertTrue(store.lastImportedAccountIDs.isEmpty)
        let reloaded = makeStore(destination, vault: vault)
        XCTAssertEqual(reloaded.accounts.map(\.id), [local.id, newID])
        XCTAssertEqual(reloaded.accounts.first?.alias, "Incoming")
        XCTAssertEqual(reloaded.accounts.first?.notes, "local note")
        XCTAssertEqual(try vault.read(for: local.id), "local session")
        XCTAssertEqual(try vault.read(for: newID), "cookie-12")
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testRejectsChangedDestinationBeforePreviewAndBeforeCommit() async throws {
        let destination = repository()
        let store = makeStore(destination)
        let staleStore = makeStore(destination)
        let incoming = ManagedAccount(userID: 1, username: "incoming", displayName: "Incoming")
        let external = ManagedAccount(userID: 2, username: "external", displayName: "External")
        let source = try backup([incoming])
        let draft = try await store.previewImport(from: source)
        try destination.save([external])
        do {
            _ = try await store.importMetadata(draft)
            XCTFail("A stale preview must not overwrite a newer account")
        } catch {}
        do {
            _ = try await staleStore.previewImport(from: source)
            XCTFail("A stale store must reload before previewing")
        } catch {}
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(staleStore.createGroup("Stale preview"))
        XCTAssertNil(store.createGroup("Stale commit"))
        XCTAssertEqual(try destination.loadGroups(), [])
        XCTAssertEqual(try destination.load(), [external])
    }

    func testDamagedSourceLeavesCommunityWritable() async throws {
        let destination = repository()
        let store = makeStore(destination)
        do {
            _ = try await store.previewImport(from: .data(Data("broken".utf8)))
            XCTFail("Must reject a damaged source")
        } catch {}
        XCTAssertEqual(store.createGroup("Still writable"), "Still writable")
        XCTAssertEqual(try destination.loadGroups(), ["Still writable"])
    }

    func testEditAfterPreviewSurvivesAndCanBePreviewedAgain() async throws {
        let destination = repository()
        var local = ManagedAccount(userID: 1, username: "local", displayName: "Local")
        try destination.save([local])
        let store = makeStore(destination)
        let source = try backup([local])
        let draft = try await store.previewImport(from: source)
        local.alias = "Edited after preview"
        store.update(local)
        do {
            _ = try await store.importMetadata(draft)
            XCTFail("Must review changes before committing")
        } catch {}
        XCTAssertEqual(try destination.load(), [local])
        let refreshed = try await store.previewImport(from: source)
        XCTAssertEqual(refreshed.preview.rows.first?.status, .conflicting)
    }

    func testStartupRecoversBeforeReadingPartiallyInstalledProfiles() throws {
        let original = repository()
        let interrupted = repository()
        let local = ManagedAccount(userID: 1, username: "local", displayName: "Local")
        try original.save([local])
        let pending = MetadataArchive(
            accounts: [ManagedAccount(userID: 2, username: "incoming", displayName: "Incoming")],
            groups: ["Incoming"], experiences: [], launchSets: []
        )
        let transaction = MetadataImportTransaction(dataDirectory: original.dataDirectory)
        try transaction.commit(expected: transaction.revision(), archive: pending) { file in
            if file == "Accounts.json" {
                try FileManager.default.copyItem(at: original.dataDirectory, to: interrupted.dataDirectory)
            }
        }
        let restarted = makeStore(interrupted)
        XCTAssertEqual(restarted.accounts, [local])
        XCTAssertTrue(restarted.groups.isEmpty)
        XCTAssertEqual(try interrupted.load(), [local])
    }

    func testDraftCannotOverwriteAnotherUsersEmptyStore() async throws {
        let first = makeStore(repository())
        let second = makeStore(repository())
        let profile = ManagedAccount(userID: 5, username: "demo", displayName: "Demo")
        let draft = try await first.previewImport(from: backup([profile]))
        do {
            _ = try await second.importMetadata(draft)
            XCTFail("The draft belongs to another store")
        } catch {}
        XCTAssertTrue(first.accounts.isEmpty)
        XCTAssertTrue(second.accounts.isEmpty)
    }

    func testCorruptLibraryPreventsImportEvenWhenAccountDataIsHealthy() async throws {
        let destination = repository()
        try destination.save([])
        let file = destination.dataDirectory.appendingPathComponent("Experiences.json")
        let damaged = Data("broken".utf8)
        try damaged.write(to: file)
        let store = makeStore(destination)
        let source = try backup([ManagedAccount(userID: 4, username: "demo", displayName: "Demo")])
        do {
            _ = try await store.previewImport(from: source)
            XCTFail("Damaged library should block import")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }

    func testPrivateLinksRequireConsentAndKeychainFailureRollsBack() async throws {
        let destination = repository()
        let link = "https://www.roblox.com/games/1?privateServerLinkCode=example-link"
        let source = try backup([ManagedAccount(userID: 7, username: "demo", displayName: "Demo", savedServer: link)])
        let locked = makeStore(destination, vault: MemoryVault(denyCapabilityWrites: true))
        let draft = try await locked.previewImport(from: source)
        XCTAssertTrue(draft.preview.hasPrivateLinks)
        do {
            _ = try await locked.importMetadata(draft, includePrivateLinks: true)
            XCTFail("Import must roll back if Keychain refuses the link")
        } catch {}
        XCTAssertTrue(locked.accounts.isEmpty)
        XCTAssertTrue(try destination.load().isEmpty)

        let retry = try await locked.previewImport(from: source)
        _ = try await locked.importMetadata(retry)
        XCTAssertEqual(locked.accounts.first?.savedServer, "")

        let vault = MemoryVault()
        let store = makeStore(destination, vault: vault)
        let consented = try await store.previewImport(from: source)
        _ = try await store.importMetadata(consented, replacingUserIDs: [7], includePrivateLinks: true)
        XCTAssertEqual(store.accounts.first?.savedServer, link)
        XCTAssertTrue(try destination.load().first?.savedServer.hasPrefix("keychain:private-server:") == true)
        XCTAssertEqual(makeStore(destination, vault: vault).accounts.first?.savedServer, link)
    }

    func testImportAddsLinksWithoutRewritingNewerKeychainValues() async throws {
        let vault = MemoryVault()
        let store = makeStore(repository(), vault: vault)
        let base = "https://www.roblox.com/games/1?privateServerLinkCode="
        let first = ManagedAccount(userID: 1, username: "first", displayName: "First", savedServer: base + "first")
        let second = ManagedAccount(userID: 2, username: "second", displayName: "Second", savedServer: base + "second")
        let initial = try await store.previewImport(from: backup([first]))
        _ = try await store.importMetadata(initial, includePrivateLinks: true)
        let firstID = try XCTUnwrap(store.accounts.first?.id)
        let draft = try await store.previewImport(from: backup([second]))
        let updated = [
            "private-server:account:\(firstID.uuidString)": base + "newer",
            "private-server:library:\(UUID().uuidString)": base + "unrelated"
        ]
        try vault.savePrivateServerCapabilities(updated)
        _ = try await store.importMetadata(draft, includePrivateLinks: true)
        let saved = try vault.readPrivateServerCapabilities()
        for (key, value) in updated { XCTAssertEqual(saved[key], value) }
        let newID = try XCTUnwrap(store.accounts.last?.id)
        XCTAssertEqual(saved["private-server:account:\(newID.uuidString)"], second.savedServer)
    }

    func testRejectsLinkWhenAnotherWriterClaimedTheSameKey() async throws {
        let destination = repository()
        let vault = MemoryVault()
        let local = ManagedAccount(userID: 5, username: "demo", displayName: "Demo")
        try destination.save([local])
        let store = makeStore(destination, vault: vault)
        let base = "https://www.roblox.com/games/1?privateServerLinkCode="
        var incoming = local
        incoming.savedServer = base + "incoming"
        let draft = try await store.previewImport(from: backup([incoming]))
        let external = ["private-server:account:\(local.id.uuidString)": base + "external"]
        try vault.savePrivateServerCapabilities(external)
        do {
            _ = try await store.importMetadata(draft, replacingUserIDs: [5], includePrivateLinks: true)
            XCTFail("An existing private server link must not be overwritten")
        } catch {}
        XCTAssertEqual(try vault.readPrivateServerCapabilities(), external)
        XCTAssertEqual(try destination.load(), [local])
        XCTAssertEqual(store.accounts, [local])
    }
}
