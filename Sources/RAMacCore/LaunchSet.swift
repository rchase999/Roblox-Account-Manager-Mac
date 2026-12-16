import Foundation

public enum ServerStrategy: Codable, Equatable, Sendable {
    case robloxChooses
    case browseBeforeLaunch
    case joinPlayer
    case privateServerLink(String)

    private enum CodingKeys: String, CodingKey { case kind, value }
    private enum Kind: String, Codable { case robloxChooses, browseBeforeLaunch, joinPlayer, privateServerLink }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(Kind.self, forKey: .kind) {
        case .robloxChooses: self = .robloxChooses
        case .browseBeforeLaunch: self = .browseBeforeLaunch
        case .joinPlayer: self = .joinPlayer
        case .privateServerLink: self = .privateServerLink(try values.decode(String.self, forKey: .value))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .robloxChooses:
            try values.encode(Kind.robloxChooses, forKey: .kind)
        case .browseBeforeLaunch:
            try values.encode(Kind.browseBeforeLaunch, forKey: .kind)
        case .joinPlayer:
            try values.encode(Kind.joinPlayer, forKey: .kind)
        case .privateServerLink(let value):
            try values.encode(Kind.privateServerLink, forKey: .kind)
            try values.encode(value, forKey: .value)
        }
    }

    public var title: String {
        switch self {
        case .robloxChooses: return "Roblox chooses"
        case .browseBeforeLaunch: return "Browse before launch"
        case .joinPlayer: return "Join a player"
        case .privateServerLink: return "Private server link"
        }
    }
}

public struct LaunchSetGame: Codable, Equatable, Sendable {
    public var placeID: Int64
    public var name: String?
    public var privateServerID: UUID?
    public var needsServerSelection: Bool

    public init(
        placeID: Int64, name: String? = nil, privateServerID: UUID? = nil,
        needsServerSelection: Bool = false
    ) {
        self.placeID = placeID
        self.name = name
        self.privateServerID = privateServerID
        self.needsServerSelection = needsServerSelection
    }

    private enum CodingKeys: String, CodingKey { case placeID, name, privateServerID, needsServerSelection }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        placeID = try values.decode(Int64.self, forKey: .placeID)
        name = try values.decodeIfPresent(String.self, forKey: .name)
        privateServerID = try values.decodeIfPresent(UUID.self, forKey: .privateServerID)
        needsServerSelection = try values.decodeIfPresent(Bool.self, forKey: .needsServerSelection) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(placeID, forKey: .placeID)
        try values.encodeIfPresent(name, forKey: .name)
        try values.encodeIfPresent(privateServerID, forKey: .privateServerID)
        if needsServerSelection { try values.encode(true, forKey: .needsServerSelection) }
    }

    public static func covers(_ accountIDs: Set<UUID>, games: [UUID: LaunchSetGame]) -> Bool {
        !accountIDs.isEmpty && accountIDs.allSatisfy { (games[$0]?.placeID ?? 0) > 0 }
    }
}

public struct LaunchSet: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var accountIDs: [UUID]
    public var groupNames: [String]
    public var placeID: Int64
    public var experienceName: String?
    public var serverStrategy: ServerStrategy
    /// Applies to the shared game only. Each override has its own server choice.
    public var needsServerSelection: Bool
    public var launchSettings: RobloxLaunchSettings?
    public var windowArrangement: WindowArrangementPolicy
    public var isPinned: Bool
    public var accountGames: [UUID: LaunchSetGame]
    public var accountSettings: [UUID: RobloxLaunchSettings]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        accountIDs: [UUID] = [],
        groupNames: [String] = [],
        placeID: Int64,
        experienceName: String? = nil,
        serverStrategy: ServerStrategy = .robloxChooses,
        needsServerSelection: Bool = false,
        launchSettings: RobloxLaunchSettings? = nil,
        windowArrangement: WindowArrangementPolicy = .savedPlacements,
        isPinned: Bool = false,
        accountGames: [UUID: LaunchSetGame] = [:],
        accountSettings: [UUID: RobloxLaunchSettings] = [:],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.accountIDs = Array(Set(accountIDs))
        self.groupNames = ManagedAccount.normalizedGroups(groupNames)
        self.placeID = placeID
        self.experienceName = experienceName
        self.serverStrategy = serverStrategy
        self.needsServerSelection = needsServerSelection
        self.launchSettings = launchSettings
        self.windowArrangement = windowArrangement
        self.isPinned = isPinned
        self.accountGames = accountGames
        self.accountSettings = accountSettings
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public mutating func setGroupSelection(
        _ group: String,
        selected: Bool,
        accounts: [ManagedAccount]
    ) {
        guard let normalizedGroup = ManagedAccount.normalizedGroups([group]).first else { return }

        let members = accounts.filter { $0.belongs(to: normalizedGroup) }
        if selected {
            groupNames = ManagedAccount.normalizedGroups(groupNames + [normalizedGroup])
            var selectedIDs = Set(accountIDs)
            for account in members where selectedIDs.insert(account.id).inserted {
                accountIDs.append(account.id)
            }
            return
        }

        groupNames.removeAll { $0.caseInsensitiveCompare(normalizedGroup) == .orderedSame }
        let remainingGroupMemberIDs = Set(accounts.compactMap { account in
            groupNames.contains(where: { account.belongs(to: $0) }) ? account.id : nil
        })
        let removedGroupMemberIDs = Set(members.map(\.id)).subtracting(remainingGroupMemberIDs)
        accountIDs.removeAll { removedGroupMemberIDs.contains($0) }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, accountIDs, groupNames, placeID, experienceName, serverStrategy, needsServerSelection, launchSettings
        case windowArrangement, isPinned, accountGames, accountSettings, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        accountIDs = Array(Set(try values.decodeIfPresent([UUID].self, forKey: .accountIDs) ?? []))
        groupNames = ManagedAccount.normalizedGroups(
            try values.decodeIfPresent([String].self, forKey: .groupNames) ?? []
        )
        placeID = try values.decode(Int64.self, forKey: .placeID)
        experienceName = try values.decodeIfPresent(String.self, forKey: .experienceName)
        serverStrategy = try values.decodeIfPresent(ServerStrategy.self, forKey: .serverStrategy) ?? .robloxChooses
        needsServerSelection = try values.decodeIfPresent(Bool.self, forKey: .needsServerSelection) ?? false
        launchSettings = try values.decodeIfPresent(RobloxLaunchSettings.self, forKey: .launchSettings)
        windowArrangement = try values.decodeIfPresent(
            WindowArrangementPolicy.self,
            forKey: .windowArrangement
        ) ?? .savedPlacements
        isPinned = try values.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        accountGames = try values.decodeIfPresent([UUID: LaunchSetGame].self, forKey: .accountGames) ?? [:]
        accountSettings = try values.decodeIfPresent([UUID: RobloxLaunchSettings].self, forKey: .accountSettings) ?? [:]
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(accountIDs, forKey: .accountIDs)
        try values.encode(groupNames, forKey: .groupNames)
        try values.encode(placeID, forKey: .placeID)
        try values.encodeIfPresent(experienceName, forKey: .experienceName)
        try values.encode(serverStrategy, forKey: .serverStrategy)
        if needsServerSelection { try values.encode(true, forKey: .needsServerSelection) }
        try values.encodeIfPresent(launchSettings, forKey: .launchSettings)
        try values.encode(windowArrangement, forKey: .windowArrangement)
        try values.encode(isPinned, forKey: .isPinned)
        if !accountGames.isEmpty { try values.encode(accountGames, forKey: .accountGames) }
        if !accountSettings.isEmpty { try values.encode(accountSettings, forKey: .accountSettings) }
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
    }
}

public typealias LaunchSetRepository = JSONFileRepository<LaunchSet>
