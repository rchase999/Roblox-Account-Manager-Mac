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

    /// Simulates item-level Keychain atomicity while two clients share one backing item.
    private final class FixtureStorage: SessionItemAccess, @unchecked Sendable {
        private let lock = NSLock()
        private var sessions: Data?
        private(set) var deniedLegacyReads = 0

        func read(_ account: String) -> (status: OSStatus, data: Data?) {
            lock.lock()
            defer { lock.unlock() }
            if account == "sessions-v1" {
                deniedLegacyReads += 1
                return (errSecInteractionNotAllowed, nil)
            }
            guard account == "sessions-v2", let sessions else { return (errSecItemNotFound, nil) }
            return (errSecSuccess, sessions)
        }

        func write(_ data: Data, account: String) -> OSStatus {
            lock.lock()
            defer { lock.unlock() }
            guard account == "sessions-v2" else { return errSecParam }
            sessions = data
            return errSecSuccess
        }

        func delete(_ account: String) -> OSStatus { errSecItemNotFound }
    }
}
