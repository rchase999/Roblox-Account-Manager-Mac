import CryptoKit
import Darwin
import Foundation

/// One transaction per Community data directory. The journal contains only checksums and a
/// random receipt. A matching receipt in the Keychain means its atomic write already succeeded.
public struct MetadataImportTransaction: Sendable {
    public struct Revision: Equatable, Sendable {
        fileprivate let checksums: [String: Data]
    }

    public enum ImportError: LocalizedError {
        case busy, changed, unsafeStorage, recoveryRequired

        public var errorDescription: String? {
            switch self {
            case .busy: return "Another import is in progress. Try again when it finishes."
            case .changed: return "Community data changed. Reload the app and review the import again."
            case .unsafeStorage: return "Community could not verify the local files. Check the data folder and its permissions."
            case .recoveryRequired: return "An interrupted import needs recovery. Unlock your Mac and reopen Community."
            }
        }
    }

    private struct Journal: Codable {
        let previous: [String: Data]
        let next: [String: Data]
        let receipt: UUID?
    }

    private static let names = ["Accounts", "Groups", "Experiences", "LaunchSets"]
    private static let files = names.flatMap { [$0 + ".backup.json", $0 + ".json"] }
    private let directory: URL
    private var staging: URL { directory.appendingPathComponent(".metadata-import", isDirectory: true) }
    private var journalURL: URL { staging.appendingPathComponent("journal.json") }
    private var manager: FileManager { .default }

    public init(dataDirectory: URL) {
        directory = dataDirectory
    }

    /// Also compare the loaded models so edits made by another app instance before preview
    /// cannot be mistaken for the current app's baseline.
    public func revision(matching archive: MetadataArchive? = nil) throws -> Revision {
        try withLock {
            try ensureNoPendingImport()
            let current = try snapshot()
            if let archive { try verify(current, matches: archive) }
            return Revision(checksums: checksums(current))
        }
    }

    /// Called before any repository gets a chance to rewrite a partially installed file.
    public func recover(vault: (any SecretVault)? = nil) throws {
        try withLock {
            // Refuse redirects before handing these paths to the ordinary repositories.
            for name in Self.files { _ = try exists(directory.appendingPathComponent(name)) }
            guard try exists(staging, isDirectory: true) else { return }
            if try exists(journalURL) {
                let journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: journalURL))
                if let receipt = journal.receipt {
                    guard let vault else { throw ImportError.recoveryRequired }
                    if try vault.readPrivateServerCapabilities()[ImportedCapabilities.receiptKey] == receipt.uuidString {
                        guard try checksums(snapshot()) == journal.next else { throw ImportError.recoveryRequired }
                        try finish()
                        return
                    }
                }
                try rollback(journal)
            } else {
                // A crash before publishing the journal or after removing it leaves only scratch files.
                try discardStaging()
            }
        }
    }

    public func commit(
        expected: Revision,
        accounts: [ManagedAccount],
        groups: [String],
        experiences: [ExperienceRecord],
        launchSets: [LaunchSet],
        vault: (any SecretVault)? = nil,
        capabilities: [String: String]? = nil
    ) throws {
        let archive = MetadataArchive(accounts: accounts, groups: groups, experiences: experiences, launchSets: launchSets)
        try commit(expected: expected, archive: archive, vault: vault, capabilities: capabilities) { _ in }
    }

    // The test hook runs immediately after each file replacement, while the lock is held.
    func commit(
        expected: Revision,
        archive: MetadataArchive,
        vault: (any SecretVault)? = nil,
        capabilities: [String: String]? = nil,
        afterWrite: (String) throws -> Void
    ) throws {
        try withLock(create: true) {
            try ensureNoPendingImport()
            let previous = try snapshot()
            guard checksums(previous) == expected.checksums else { throw ImportError.changed }
            guard capabilities == nil || vault != nil else { throw ImportError.unsafeStorage }
            try verifyRedaction(previous)

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var next = [
                "Accounts.json": try encoder.encode(archive.accounts),
                "Groups.json": try encoder.encode(ManagedAccount.normalizedGroups(archive.groups)),
                "Experiences.json": try encoder.encode(archive.experiences),
                "LaunchSets.json": try encoder.encode(archive.launchSets)
            ]
            try verifyRedaction(next)
            try verify(next, matches: archive)
            for name in Self.names {
                let backup = name + ".backup.json"
                if let old = previous[name + ".json"] {
                    next[backup] = old
                } else if previous[backup] != nil {
                    throw ImportError.recoveryRequired
                }
            }
            let journal = Journal(
                previous: expected.checksums,
                next: checksums(next),
                receipt: capabilities == nil ? nil : UUID()
            )
            try stage(previous: previous, next: next, journal: journal)
            do {
                for name in Self.files where next[name] != nil {
                    let target = directory.appendingPathComponent(name)
                    guard try checksum(target) == journal.previous[name] else { throw ImportError.changed }
                    try replace(target, with: staging.appendingPathComponent("new-" + name))
                    try afterWrite(name)
                }
                guard try checksums(snapshot()) == journal.next else { throw ImportError.changed }
                if let capabilities, let receipt = journal.receipt, let vault {
                    try vault.importPrivateServerCapabilities(capabilities, receipt: receipt)
                } else {
                    try finish()
                    return
                }
            } catch {
                do { try rollback(journal) }
                catch { throw ImportError.recoveryRequired }
                throw error
            }
            // The receipt committed the files. A cleanup failure must never undo just one side.
            do { try finish() }
            catch { throw ImportError.recoveryRequired }
        }
    }

    private func stage(previous: [String: Data], next: [String: Data], journal: Journal) throws {
        if try exists(staging, isDirectory: true) { try discardStaging() }
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            for (name, contents) in previous {
                try write(contents, to: staging.appendingPathComponent("old-" + name))
            }
            for (name, contents) in next {
                try write(contents, to: staging.appendingPathComponent("new-" + name))
            }
            guard try checksums(snapshot()) == journal.previous else { throw ImportError.changed }
            try write(JSONEncoder().encode(journal), to: journalURL)
        } catch {
            try? discardStaging()
            throw error
        }
    }

    private func rollback(_ journal: Journal) throws {
        let current = try checksums(snapshot())
        // Never trust paths from a journal. Validate every replacement before restoring any.
        guard Self.names.allSatisfy({ journal.next[$0 + ".json"] != nil }),
              journal.previous.keys.allSatisfy({ journal.next[$0] != nil }),
              journal.next.keys.allSatisfy({ Self.files.contains($0) })
        else { throw ImportError.recoveryRequired }
        let changed = Self.files.filter { current[$0] != journal.previous[$0] }
        for name in changed {
            guard current[name] == journal.next[name],
                  try checksum(staging.appendingPathComponent("old-" + name)) == journal.previous[name]
            else { throw ImportError.recoveryRequired }
        }
        for name in changed {
            let target = directory.appendingPathComponent(name)
            if journal.previous[name] == nil {
                try manager.removeItem(at: target)
            } else {
                try replace(target, with: staging.appendingPathComponent("old-" + name))
            }
        }
        try finish()
    }

    private func ensureNoPendingImport() throws {
        if try exists(staging, isDirectory: true), try exists(journalURL) { throw ImportError.recoveryRequired }
    }

    private func finish() throws {
        try manager.removeItem(at: journalURL)
        try? discardStaging()
    }

    private func discardStaging() throws {
        for name in Self.files {
            for prefix in ["old-", "new-"] {
                let file = staging.appendingPathComponent(prefix + name)
                if try exists(file) { try manager.removeItem(at: file) }
            }
        }
        // Only remove an empty directory, never unknown contents.
        guard rmdir(staging.path) == 0 else { throw ImportError.unsafeStorage }
    }

    private func withLock<T>(create: Bool = false, _ body: () throws -> T) throws -> T {
        guard directory.isFileURL else { throw ImportError.unsafeStorage }
        if try !exists(directory, isDirectory: true) {
            guard create else { return try body() }
            try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        // Darwin open(2) acquires an advisory lock atomically without a mutable lock file.
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK | O_NONBLOCK)
        guard fd >= 0 else { throw errno == EWOULDBLOCK ? ImportError.busy : ImportError.unsafeStorage }
        defer { close(fd) }
        return try body()
    }

    private func exists(_ url: URL, isDirectory: Bool = false) throws -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw ImportError.unsafeStorage
        }
        guard info.st_uid == geteuid(),
              info.st_mode & S_IFMT == (isDirectory ? S_IFDIR : S_IFREG),
              isDirectory || info.st_nlink == 1 else { throw ImportError.unsafeStorage }
        return true
    }

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func replace(_ target: URL, with source: URL) throws {
        guard try exists(source), rename(source.path, target.path) == 0 else { throw ImportError.unsafeStorage }
    }

    private func snapshot() throws -> [String: Data] {
        var result: [String: Data] = [:]
        for name in Self.files {
            let url = directory.appendingPathComponent(name)
            if try exists(url) { result[name] = try Data(contentsOf: url) }
        }
        return result
    }

    private func checksums(_ files: [String: Data]) -> [String: Data] {
        files.mapValues { Data(SHA256.hash(data: $0)) }
    }

    private func checksum(_ url: URL) throws -> Data? {
        guard try exists(url) else { return nil }
        return Data(SHA256.hash(data: try Data(contentsOf: url)))
    }

    /// Old files are copied byte-for-byte to allow exact rollback. Check both generations
    /// before staging, including legacy backups the ordinary loader might not have read.
    private func verifyRedaction(_ files: [String: Data]) throws {
        for suffix in [".json", ".backup.json"] {
            if let data = files["Accounts" + suffix] {
                let accounts = try JSONDecoder().decode([ManagedAccount].self, from: data)
                guard accounts.allSatisfy({
                    $0.notes.isEmpty && RobloxLaunchURLBuilder.privateLinkCode(from: $0.savedServer) == nil
                        && RobloxLaunchURLBuilder.privateShareCode(from: $0.savedServer) == nil
                }) else { throw ImportError.unsafeStorage }
            }
            if let data = files["LaunchSets" + suffix] {
                let sets = try JSONDecoder().decode([LaunchSet].self, from: data)
                guard sets.allSatisfy({
                    guard case .privateServerLink(let link) = $0.serverStrategy else { return true }
                    return link.hasPrefix("keychain:private-server:")
                }) else { throw ImportError.unsafeStorage }
            }
        }
    }

    private func verify(_ files: [String: Data], matches archive: MetadataArchive) throws {
        func records<T: Decodable>(_ name: String) throws -> [T] {
            guard let data = files[name + ".json"] else { return [] }
            return try JSONDecoder().decode([T].self, from: data)
        }
        let accounts: [ManagedAccount] = try records("Accounts")
        let groups: [String] = try records("Groups")
        let sets: [LaunchSet] = try records("LaunchSets")
        try MetadataArchiveService().validateAccounts(accounts)

        // LaunchSet decodes membership as a set, so array order is not stable across loads.
        func ordered(_ set: LaunchSet) -> LaunchSet {
            var copy = set
            copy.accountIDs.sort { $0.uuidString < $1.uuidString }
            return copy
        }
        let local = archive.accounts.map { account in
            var copy = account
            copy.notes = ""
            return copy
        }
        guard accounts == local,
              ManagedAccount.normalizedGroups(groups + accounts.flatMap(\.groups))
                == ManagedAccount.normalizedGroups(archive.groups + local.flatMap(\.groups)),
              try records("Experiences") == archive.experiences,
              sets.map(ordered) == archive.launchSets.map(ordered) else { throw ImportError.changed }
    }
}
