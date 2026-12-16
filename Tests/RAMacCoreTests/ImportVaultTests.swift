import Foundation
import Security
import XCTest
@testable import RAMacCore

final class ImportVaultTests: XCTestCase {
    func testImportsPreserveAnotherInstancesNewerSignInAndLinksAndProtectReceipt() throws {
        let storage = FixtureStorage()
        let importer = KeychainVault(access: storage)
        let other = KeychainVault(access: storage)
        let id = UUID()
        let saved = "private-server:library:\(UUID().uuidString)"
        let added = "private-server:account:\(UUID().uuidString)"
        let receipt = UUID()
        try importer.save("before", for: id)
        try importer.savePrivateServerCapabilities([saved: "before"])
        XCTAssertEqual(try importer.read(for: id), "before")
        try other.save("updated", for: id)
        try other.savePrivateServerCapabilities([saved: "updated"])
        try importer.importPrivateServerCapabilities([added: "new"], receipt: receipt)

        XCTAssertEqual(try other.read(for: id), "updated")
        let expected = [saved: "updated", added: "new", ImportedCapabilities.receiptKey: receipt.uuidString]
        XCTAssertEqual(try other.readPrivateServerCapabilities(), expected)
        for key in [added, saved, id.uuidString, ImportedCapabilities.receiptKey] {
            XCTAssertThrowsError(try importer.importPrivateServerCapabilities([key: "collision"], receipt: UUID()))
        }
        XCTAssertEqual(try importer.readPrivateServerCapabilities(), expected)
        try other.savePrivateServerCapabilities([added: "modified", ImportedCapabilities.receiptKey: "invalid"])
        XCTAssertEqual(try importer.readPrivateServerCapabilities()[ImportedCapabilities.receiptKey], receipt.uuidString)
        XCTAssertEqual(try importer.read(for: id), "updated")
    }

    func testConcurrentContainerWritersKeepEachAddition() throws {
        let storage = FixtureStorage()
        let ids = (0..<12).map { _ in UUID() }
        DispatchQueue.concurrentPerform(iterations: ids.count) { index in
            let vault = KeychainVault(access: storage)
            do {
                try vault.save("fixture", for: ids[index])
                let key = "private-server:launch-set:" + ids[index].uuidString
                try vault.importPrivateServerCapabilities([key: "fixture"], receipt: UUID())
            } catch {
                XCTFail("Concurrent write failed")
            }
        }
        let vault = KeychainVault(access: storage)
        let links = try vault.readPrivateServerCapabilities()
        for id in ids {
            XCTAssertEqual(try vault.read(for: id), "fixture")
            XCTAssertEqual(links["private-server:launch-set:" + id.uuidString], "fixture")
        }
        XCTAssertEqual(storage.deniedLegacyReads, 1)
    }

    func testDeniedLegacyAccessIsNotRepeatedOnFreshReads() throws {
        let storage = FixtureStorage()
        let vault = KeychainVault(access: storage)
        XCTAssertTrue(try vault.readPrivateServerCapabilities().isEmpty)
        XCTAssertTrue(try vault.readPrivateServerCapabilities().isEmpty)
        XCTAssertEqual(storage.deniedLegacyReads, 1)
    }

    func testStartupReadsOneScopedNoteSnapshotAndMigratesMissingNotesOnce() throws {
        let storage = FixtureStorage()
        let vault: any ProfileNoteVault = KeychainProfileNoteVault(access: storage)
        let ids = (0..<1000).map { _ in UUID() }
        let unrelated = UUID()
        try vault.saveNote("existing", for: ids[0])
        try vault.saveNote("unrelated", for: unrelated)
        let reads = storage.noteReads
        let writes = storage.noteWrites
        let legacy = [ids[0]: "older", ids[1]: "new", ids[2]: "other", UUID(): "out of scope"]
        let notes = try vault.loadNotes(for: Set(ids), migrating: legacy)
        XCTAssertEqual(notes, [ids[0]: "existing", ids[1]: "new", ids[2]: "other"])
        XCTAssertEqual(storage.noteReads, reads + 1)
        XCTAssertEqual(storage.noteWrites, writes + 1)
        XCTAssertEqual(try vault.readNote(for: unrelated), "unrelated")
        XCTAssertEqual(try vault.readNote(for: ids[1]), "new")
        let other = KeychainProfileNoteVault(access: storage)
        try other.saveNote("edited", for: ids[0])
        XCTAssertEqual(try vault.loadNotes(for: [ids[0]], migrating: [:]), [ids[0]: "edited"])
    }

    func testConcurrentNoteEditsPreserveOtherNotesAndNeverReviveDeletedNotes() throws {
        let storage = FixtureStorage()
        let first = KeychainProfileNoteVault(access: storage)
        let second = KeychainProfileNoteVault(access: storage)
        let removedID = UUID()
        let editedID = UUID()
        try first.saveNote("deleted", for: removedID)
        try first.saveNote("before", for: editedID)
        try second.deleteNote(for: removedID)
        try second.saveNote("after", for: editedID)

        let ids = (0..<12).map { _ in UUID() }
        DispatchQueue.concurrentPerform(iterations: ids.count) { index in
            let writer = index.isMultiple(of: 2) ? first : second
            do {
                try writer.saveNote("fixture", for: ids[index])
            } catch {
                XCTFail("Concurrent note save failed")
            }
        }
        let reader = KeychainProfileNoteVault(access: storage)
        XCTAssertNil(try reader.readNote(for: removedID))
        XCTAssertEqual(try reader.readNote(for: editedID), "after")
        for id in ids {
            XCTAssertEqual(try reader.readNote(for: id), "fixture")
        }
    }

    /// Simulates item-level Keychain atomicity while two clients share one backing item.
    private final class FixtureStorage: SessionItemAccess, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        private(set) var deniedLegacyReads = 0
        private(set) var noteReads = 0
        private(set) var noteWrites = 0

        func read(_ account: String) -> (status: OSStatus, data: Data?) {
            lock.lock()
            defer { lock.unlock() }
            if account == "notes-v1" { noteReads += 1 }
            if account == "sessions-v1" {
                deniedLegacyReads += 1
                return (errSecInteractionNotAllowed, nil)
            }
            guard let value = items[account] else { return (errSecItemNotFound, nil) }
            return (errSecSuccess, value)
        }

        func write(_ data: Data, account: String) -> OSStatus {
            lock.lock()
            defer { lock.unlock() }
            guard account == "sessions-v2" || account == "notes-v1" else { return errSecParam }
            if account == "notes-v1" { noteWrites += 1 }
            items[account] = data
            return errSecSuccess
        }

        func delete(_ account: String) -> OSStatus { errSecItemNotFound }
    }
}
