import Foundation

public struct MetadataArchive: Codable, Equatable, Sendable {
    public let formatVersion: Int
    public let exportedAt: Date
    public var accounts: [ManagedAccount]
    public var groups: [String]
    public var experiences: [ExperienceRecord]
    public var launchSets: [LaunchSet]

    public init(
        formatVersion: Int = 1,
        exportedAt: Date = Date(),
        accounts: [ManagedAccount],
        groups: [String],
        experiences: [ExperienceRecord],
        launchSets: [LaunchSet]
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.accounts = accounts
        self.groups = groups
        self.experiences = experiences
        self.launchSets = launchSets
    }
}

public struct MetadataImportResult: Equatable, Sendable {
    public let accounts: [ManagedAccount]
    public let groups: [String]
    public let experiences: [ExperienceRecord]
    public let launchSets: [LaunchSet]
    public let importedAccountCount: Int
}

extension LaunchSet {
    /// Keep the need for a server choice when private details cannot travel.
    /// A private library ID is local even when the user opts into portable links.
    mutating func prepareServersForTransfer(allowPrivateLinks: Bool) -> (hasLink: Bool, missing: Int) {
        var hasLink = false
        if case .privateServerLink(let value) = serverStrategy {
            let link = RobloxServerSelection.savedValue(value).persistedValue
            if allowPrivateLinks && !link.isEmpty {
                serverStrategy = .privateServerLink(link)
                hasLink = true
            } else {
                serverStrategy = .robloxChooses
                needsServerSelection = true
            }
        }
        var missing = needsServerSelection ? 1 : 0
        for (id, game) in accountGames {
            if game.privateServerID != nil {
                // The private-server picker uses the library label as the game name.
                accountGames[id] = LaunchSetGame(placeID: game.placeID, needsServerSelection: true)
                missing += 1
            } else if game.needsServerSelection {
                missing += 1
            }
        }
        return (hasLink, missing)
    }
}

public struct MetadataArchiveService: Sendable {
    public static let maximumArchiveBytes = 10 * 1024 * 1024
    private static let maximumAccounts = 10_000
    private static let maximumGroups = 5_000
    private static let maximumExperiences = 50_000
    private static let maximumLaunchSets = 10_000
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init() {
        encoder = JSONEncoder()
        decoder = JSONDecoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    public func exportData(
        accounts: [ManagedAccount],
        groups: [String],
        experiences: [ExperienceRecord],
        launchSets: [LaunchSet],
        includePrivateLinks: Bool = false
    ) throws -> Data {
        let safeAccounts = accounts.map { account -> ManagedAccount in
            var safe = account
            safe.notes = ""
            safe.savedPlaceID = RobloxGameReference.placeID(from: account.savedPlaceID).map(String.init) ?? ""
            safe.savedServer = includePrivateLinks ? RobloxServerSelection.savedValue(safe.savedServer).persistedValue : ""
            return safe
        }
        let safeSets = launchSets.map { set -> LaunchSet in
            var safe = set
            _ = safe.prepareServersForTransfer(allowPrivateLinks: includePrivateLinks)
            return safe
        }
        return try encoder.encode(MetadataArchive(
            accounts: safeAccounts,
            groups: ManagedAccount.normalizedGroups(groups),
            experiences: experiences,
            launchSets: safeSets
        ))
    }

    public func importData(
        _ data: Data,
        existingAccounts: [ManagedAccount],
        existingGroups: [String],
        existingExperiences: [ExperienceRecord],
        existingLaunchSets: [LaunchSet],
        includePrivateLinks: Bool = false
    ) throws -> MetadataImportResult {
        var archive = try decodeArchive(data)
        _ = try archive.prepareForImport(allowPrivateLinks: includePrivateLinks)
        return importData(archive, existing: MetadataArchive(
            accounts: existingAccounts,
            groups: existingGroups,
            experiences: existingExperiences,
            launchSets: existingLaunchSets
        ), replacingUserIDs: nil)
    }

    func decodeArchive(_ data: Data) throws -> MetadataArchive {
        guard data.count <= Self.maximumArchiveBytes else { throw ArchiveError.tooLarge }
        let archive = try decoder.decode(MetadataArchive.self, from: data)
        try validate(archive)
        return archive
    }

    func validate(_ archive: MetadataArchive) throws {
        guard archive.formatVersion == 1 else { throw ArchiveError.unsupportedVersion }
        guard archive.accounts.count <= Self.maximumAccounts,
              archive.groups.count <= Self.maximumGroups,
              archive.experiences.count <= Self.maximumExperiences,
              archive.launchSets.count <= Self.maximumLaunchSets else {
            throw ArchiveError.tooManyRecords
        }
        try validateAccounts(archive.accounts)
        guard Set(archive.launchSets.map(\.id)).count == archive.launchSets.count else {
            throw ArchiveError.duplicateLaunchSet
        }
    }

    func validateAccounts(_ accounts: [ManagedAccount]) throws {
        guard Set(accounts.map(\.id)).count == accounts.count,
              Set(accounts.map(\.userID)).count == accounts.count else {
            throw ArchiveError.duplicateAccountIdentity
        }
    }

    // A nil selection preserves the original archive API's replace-all behavior.
    // Migration previews always pass an explicit selection, empty by default.
    func importData(
        _ archive: MetadataArchive,
        existing: MetadataArchive,
        replacingUserIDs: Set<Int64>?
    ) -> MetadataImportResult {
        var accounts = existing.accounts
        var accountIndexByUserID: [Int64: Int] = [:]
        for (index, account) in accounts.enumerated() {
            accountIndexByUserID[account.userID] = accountIndexByUserID[account.userID] ?? index
        }
        var importedCount = 0
        var accountIDMap: [UUID: UUID] = [:]
        for imported in archive.accounts {
            if let index = accountIndexByUserID[imported.userID] {
                let local = accounts[index]
                accountIDMap[imported.id] = local.id
                guard replacingUserIDs?.contains(imported.userID) ?? true else { continue }
                var merged = imported
                merged.id = local.id
                merged.createdAt = local.createdAt
                merged.notes = local.notes
                if replacingUserIDs != nil {
                    merged.lastUsed = local.lastUsed
                    merged.avatarURLString = local.avatarURLString
                }
                if !local.savedServer.isEmpty {
                    merged.savedServer = local.savedServer
                    merged.savedPlaceID = local.savedPlaceID
                }
                accounts[index] = merged
            } else {
                var newAccount = imported
                // An archive UUID must never pick up an orphaned sign-in or note.
                newAccount.id = UUID()
                newAccount.notes = ""
                accounts.append(newAccount)
                accountIndexByUserID[newAccount.userID] = accounts.endIndex - 1
                accountIDMap[imported.id] = newAccount.id
                importedCount += 1
            }
        }

        var experiences = Dictionary(existing.experiences.map { ($0.placeID, $0) }) { current, _ in current }
        for imported in archive.experiences {
            if let current = experiences[imported.placeID] {
                var merged = current.lastLaunchedAt >= imported.lastLaunchedAt ? current : imported
                merged.launchCount = max(current.launchCount, imported.launchCount)
                merged.isFavorite = current.isFavorite || imported.isFavorite
                experiences[imported.placeID] = merged
            } else {
                experiences[imported.placeID] = imported
            }
        }

        var sets = Dictionary(existing.launchSets.map { ($0.id, $0) }) { current, _ in current }
        for imported in archive.launchSets where sets[imported.id] == nil {
            var mapped = imported
            mapped.accountIDs = imported.accountIDs.compactMap { accountIDMap[$0] }
            mapped.accountGames = Dictionary(imported.accountGames.compactMap { id, game in
                accountIDMap[id].map { ($0, game) }
            }, uniquingKeysWith: { first, _ in first })
            mapped.accountSettings = Dictionary(imported.accountSettings.compactMap { id, settings in
                accountIDMap[id].map { ($0, settings) }
            }, uniquingKeysWith: { first, _ in first })
            if case .custom(let assignments) = imported.windowArrangement {
                mapped.windowArrangement = .custom(assignments.compactMap { assignment in
                    guard let accountID = accountIDMap[assignment.accountID] else { return nil }
                    return WindowLayoutAssignment(
                        accountID: accountID,
                        displayID: assignment.displayID,
                        displayName: assignment.displayName,
                        displayPixelWidth: assignment.displayPixelWidth,
                        displayPixelHeight: assignment.displayPixelHeight,
                        region: assignment.region,
                        relativeFrame: assignment.relativeFrame
                    )
                })
            }
            sets[imported.id] = mapped
        }
        return MetadataImportResult(
            accounts: accounts,
            groups: ManagedAccount.normalizedGroups(existing.groups + archive.groups + accounts.flatMap(\.groups)),
            experiences: experiences.values.sorted {
                $0.lastLaunchedAt == $1.lastLaunchedAt ? $0.placeID < $1.placeID : $0.lastLaunchedAt > $1.lastLaunchedAt
            },
            launchSets: sets.values.sorted {
                let order = $0.name.localizedCaseInsensitiveCompare($1.name)
                return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
            },
            importedAccountCount: importedCount
        )
    }

    public enum ArchiveError: LocalizedError {
        case unsupportedVersion
        case tooLarge
        case tooManyRecords
        case duplicateAccountIdentity
        case duplicateLaunchSet

        public var errorDescription: String? {
            switch self {
            case .unsupportedVersion:
                return "This backup was made by an unsupported app version."
            case .tooLarge:
                return "This backup is larger than the 10 MB safety limit."
            case .tooManyRecords:
                return "This backup contains too many records to import safely."
            case .duplicateAccountIdentity:
                return "This backup contains duplicate account identities and cannot be imported safely."
            case .duplicateLaunchSet:
                return "This backup contains duplicate Launch Sets and cannot be imported safely."
            }
        }
    }
}
