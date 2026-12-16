import CryptoKit
import Darwin
import Foundation

public enum MigrationSource: Sendable {
    case legacy(URL)
    case backup(URL)
    case data(Data)

    public static var currentUserLegacy: Self {
        .legacy(AccountRepository.defaultDataDirectory().deletingLastPathComponent()
            .appendingPathComponent("Roblox Account Manager", isDirectory: true))
    }
}

public enum MigrationError: LocalizedError, Equatable {
    case unreadable, corrupt, sourceChanged, unsafeFile

    public var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Community can’t read this source. Check file permissions or choose another backup."
        case .corrupt:
            return "The selected data is damaged or unrecognized. Choose a different backup."
        case .sourceChanged:
            return "The source changed after the preview. Preview it again before importing."
        case .unsafeFile:
            return "Choose a regular backup file or use your own original profile folder without symbolic links."
        }
    }
}

public struct MigrationPreview: Sendable {
    public struct Row: Sendable {
        public enum Status: Sendable { case new, matching, conflicting }

        public let userID: Int64
        public let username: String
        public let status: Status
        public let changedFields: [String]
        public let differences: [String]

        fileprivate init(_ incoming: ManagedAccount, local: ManagedAccount?) {
            userID = incoming.userID
            username = Self.display(incoming.username)
            guard let local else {
                status = .new
                changedFields = []
                differences = []
                return
            }
            var changes = [(String, String)]()
            func compare(_ field: String, _ before: String, _ after: String) {
                guard before != after else { return }
                changes.append((field, "\(field.capitalized) · \(Self.display(before)) → \(Self.display(after))"))
            }
            compare("username", local.username, incoming.username)
            compare("display name", local.displayName, incoming.displayName)
            compare("alias", local.alias, incoming.alias)
            compare("groups", local.groups.formatted(), incoming.groups.formatted())
            if local.savedServer.isEmpty {
                compare("saved game", local.savedPlaceID, incoming.savedPlaceID)
                if !incoming.savedServer.isEmpty {
                    changes.append(("private link", "Private link available with consent"))
                }
            }
            status = changes.isEmpty ? .matching : .conflicting
            changedFields = changes.map(\.0)
            differences = changes.map(\.1)
        }

        private static func display(_ value: String) -> String {
            guard !value.isEmpty else { return "None" }
            let lower = value.lowercased()
            if ["roblosecurity", "authentication-ticket", "privateserverlinkcode", "keychain:", "://"]
                .contains(where: lower.contains) { return "Hidden" }
            let singleLine = value.components(separatedBy: .newlines).joined(separator: " ")
            return singleLine.count > 120 ? String(singleLine.prefix(120)) + "…" : singleLine
        }
    }

    public let rows: [Row]
    public let hasPrivateLinks: Bool
    public let unsupportedServerCount: Int
    public let recoveredFiles: [String]
    public var groupCount: Int { incoming.groups.count }
    public var experienceCount: Int { incoming.experiences.count }
    public var launchSetCount: Int { incoming.launchSets.count }
    public var isEmpty: Bool { rows.isEmpty && groupCount == 0 && experienceCount == 0 && launchSetCount == 0 }

    private let source: MigrationSource
    private let revision: [String: SHA256.Digest]
    private let existing: MetadataArchive
    private let incoming: MetadataArchive

    public init(source: MigrationSource, existing: MetadataArchive) throws {
        let snapshot = try MigrationSnapshot(source)
        self.source = source
        self.existing = existing
        revision = snapshot.revision
        recoveredFiles = snapshot.recoveredFiles

        var archive = snapshot.archive
        let supportsLinks: Bool
        if case .legacy = source { supportsLinks = false } else { supportsLinks = true }
        let summary = try archive.prepareForImport(allowPrivateLinks: supportsLinks)
        hasPrivateLinks = summary.hasLinks
        unsupportedServerCount = summary.dropped
        incoming = archive
        let local = Dictionary(existing.accounts.map { ($0.userID, $0) }, uniquingKeysWith: { first, _ in first })
        rows = archive.accounts.map { Row($0, local: local[$0.userID]) }
    }

    public func result(
        replacingUserIDs: Set<Int64> = [],
        includePrivateLinks: Bool = false
    ) throws -> MetadataImportResult {
        // Compare the original bytes, not re-encoded records with generated defaults.
        guard let current = try? MigrationSnapshot(source), current.revision == revision else {
            throw MigrationError.sourceChanged
        }
        var archive = incoming
        if !includePrivateLinks && hasPrivateLinks {
            _ = try archive.prepareForImport(allowPrivateLinks: false)
        }
        let conflicts = rows.lazy.filter { $0.status == .conflicting }.map(\.userID)
        return MetadataArchiveService().importData(
            archive, existing: existing, replacingUserIDs: replacingUserIDs.intersection(conflicts)
        )
    }
}

extension MetadataArchive {
    // Only a user-selected archive can carry portable links. A Keychain reference
    // or saved library UUID is meaningful solely to the installation that wrote it.
    mutating func prepareForImport(allowPrivateLinks: Bool) throws -> (hasLinks: Bool, dropped: Int) {
        try resolveSourceGroups()
        var hasLinks = false
        var dropped = 0
        func portableLink(_ raw: String) -> String? {
            let value = RobloxServerSelection.savedValue(raw).persistedValue
            guard allowPrivateLinks, !value.isEmpty else {
                dropped += 1
                return nil
            }
            hasLinks = true
            return value
        }
        for index in accounts.indices {
            accounts[index].notes = ""
            // Some legacy game fields hold a full URL. Keep only the numeric place.
            let game = accounts[index].savedPlaceID
            if !RobloxServerSelection.savedValue(game).persistedValue.isEmpty { dropped += 1 }
            accounts[index].savedPlaceID = RobloxGameReference.placeID(from: game).map(String.init) ?? ""
            let value = accounts[index].savedServer
            if !value.isEmpty { accounts[index].savedServer = portableLink(value) ?? "" }
        }
        for index in launchSets.indices {
            if case .privateServerLink(let value) = launchSets[index].serverStrategy {
                launchSets[index].serverStrategy = portableLink(value).map(ServerStrategy.privateServerLink)
                    ?? .robloxChooses
            }
            for (id, game) in launchSets[index].accountGames where game.privateServerID != nil {
                launchSets[index].accountGames[id]?.privateServerID = nil
                dropped += 1
            }
        }
        return (hasLinks, dropped)
    }

    // Resolve group names only against the source. A same-named local group
    // must never add an unrelated signed-in account to an imported Launch Set.
    private mutating func resolveSourceGroups() throws {
        guard launchSets.contains(where: { !$0.groupNames.isEmpty }) else { return }
        func key(_ group: String) -> String { group.folding(options: .caseInsensitive, locale: nil) }
        var members: [String: [UUID]] = [:]
        for account in accounts {
            for group in account.groups { members[key(group), default: []].append(account.id) }
        }
        // Bound materialized memberships to the equivalent archive budget in UUIDs.
        var remaining = MetadataArchiveService.maximumArchiveBytes / 39
        for index in launchSets.indices where !launchSets[index].groupNames.isEmpty {
            var ids = Set(launchSets[index].accountIDs)
            for group in launchSets[index].groupNames {
                guard let matches = members[key(group)] else { continue }
                guard matches.count <= remaining else { throw MetadataArchiveService.ArchiveError.tooManyRecords }
                remaining -= matches.count
                ids.formUnion(matches)
            }
            launchSets[index].accountIDs = Array(ids)
            launchSets[index].groupNames = []
        }
    }
}

// Decode only the four supported metadata files. Repository recovery writes to
// the primary file, so a preview reads the fallback directly and never calls load().
private struct MigrationSnapshot {
    var revision: [String: SHA256.Digest] = [:]
    var recoveredFiles: [String] = []
    var archive = MetadataArchive(accounts: [], groups: [], experiences: [], launchSets: [])

    init(_ source: MigrationSource) throws {
        let service = MetadataArchiveService()
        do {
            switch source {
            case .data(let data):
                archive = try service.decodeArchive(data)
                revision["archive"] = SHA256.hash(data: data)
            case .backup(let url):
                guard url.isFileURL else { throw MigrationError.unsafeFile }
                guard let data = try read(url.path, relativeTo: AT_FDCWD) else { throw MigrationError.unreadable }
                archive = try service.decodeArchive(data)
            case .legacy(let directory):
                guard directory.isFileURL else { throw MigrationError.unsafeFile }
                let fd = open(directory.path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
                guard fd >= 0 else {
                    if errno == ENOENT { return }
                    throw Self.fileError()
                }
                defer { close(fd) }
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_uid == geteuid() else { throw MigrationError.unsafeFile }
                archive.accounts = try records("Accounts", in: fd, validate: service.validateAccounts)
                archive.groups = try records("Groups", in: fd)
                archive.experiences = try records("Experiences", in: fd)
                archive.launchSets = try records("LaunchSets", in: fd)
                try service.validate(archive)
            }
        } catch is DecodingError {
            throw MigrationError.corrupt
        }
    }

    private mutating func records<T: Decodable>(
        _ name: String, in directory: Int32, validate: ([T]) throws -> Void = { _ in }
    ) throws -> [T] {
        let primary = try read("\(name).json", relativeTo: directory)
        if let primary, let rows = try? JSONDecoder().decode([T].self, from: primary),
           (try? validate(rows)) != nil { return rows }
        let backupName = "\(name).backup.json"
        guard let backup = try read(backupName, relativeTo: directory) else {
            if primary == nil { return [] }
            throw MigrationError.corrupt
        }
        let rows = try JSONDecoder().decode([T].self, from: backup)
        try validate(rows)
        recoveredFiles.append(backupName)
        return rows
    }

    private mutating func read(_ name: String, relativeTo directory: Int32) throws -> Data? {
        // openat(2) anchors legacy reads to the checked directory, even if a
        // concurrent rename swaps the folder while the preview is being built.
        let fd = openat(directory, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw Self.fileError()
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              directory == AT_FDCWD || (info.st_uid == geteuid() && info.st_nlink == 1) else {
            throw MigrationError.unsafeFile
        }
        let limit = MetadataArchiveService.maximumArchiveBytes
        guard info.st_size <= limit else { throw MetadataArchiveService.ArchiveError.tooLarge }
        let data: Data
        do { data = try handle.read(upToCount: limit + 1) ?? Data() }
        catch { throw MigrationError.unreadable }
        guard data.count <= limit else { throw MetadataArchiveService.ArchiveError.tooLarge }
        guard data.count == info.st_size else { throw MigrationError.sourceChanged }
        revision[name] = SHA256.hash(data: data)
        return data
    }

    private static func fileError() -> MigrationError {
        errno == ELOOP || errno == ENOTDIR ? .unsafeFile : .unreadable
    }
}
