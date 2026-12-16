import Foundation
import XCTest
@testable import RAMacCore

final class PrivateMetadataFileTests: XCTestCase {
    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func permissions(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return try XCTUnwrap(attributes[.posixPermissions] as? Int)
    }

    func testExportAndReplacementArePrivateWithoutChangingSelectedFolder() throws {
        let root = try folder()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        let output = root.appendingPathComponent("backup.json")
        for data in [Data([1]), Data([2])] {
            try PrivateMetadataFile.export(data, to: output)
            XCTAssertEqual(try Data(contentsOf: output), data)
            XCTAssertEqual(try permissions(output), 0o600)
            XCTAssertEqual(try permissions(root), 0o755)
        }
    }

    func testRepositoriesKeepBackupsAndRestoredFilesPrivate() throws {
        let root = try folder().appendingPathComponent("Community")
        let accounts = AccountRepository(dataDirectory: root)
        let records = JSONFileRepository<String>(fileName: "Records.json", dataDirectory: root)
        for name in ["One", "Two"] {
            try accounts.save([ManagedAccount(userID: 1, username: name, displayName: name)])
            try accounts.saveGroups([name])
            try records.save([name])
        }
        XCTAssertEqual(try permissions(root), 0o700)
        for name in ["Accounts", "Groups", "Records", "Accounts.backup", "Records.backup"] {
            XCTAssertEqual(try permissions(root.appendingPathComponent(name + ".json")), 0o600)
        }
        let file = root.appendingPathComponent("Records.json")
        try Data("broken".utf8).write(to: file)
        XCTAssertTrue(try records.loadWithRecovery().recoveredFromBackup)
        XCTAssertEqual(try permissions(file), 0o600)
    }

    func testRejectsRedirectedFilesAndDirectoriesWithoutChangingDestination() throws {
        let root = try folder()
        let file = root.appendingPathComponent("metadata.json")
        let alias = root.appendingPathComponent("alias.json")
        let otherFolder = try folder()
        let folderAlias = root.appendingPathComponent("redirect")
        let original = Data("original".utf8)
        try original.write(to: file)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
        try FileManager.default.createSymbolicLink(at: folderAlias, withDestinationURL: otherFolder)
        XCTAssertThrowsError(try PrivateMetadataFile.export(Data(), to: alias))
        XCTAssertThrowsError(try PrivateMetadataFile.read(alias))
        XCTAssertThrowsError(try PrivateMetadataFile.write(Data(), to: folderAlias.appendingPathComponent("data")))
        let duplicate = root.appendingPathComponent("hardlink.json")
        try FileManager.default.linkItem(at: file, to: duplicate)
        XCTAssertThrowsError(try PrivateMetadataFile.read(duplicate))
        XCTAssertThrowsError(try PrivateMetadataFile.export(Data(), to: duplicate))
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: otherFolder.path).isEmpty)
    }
}
