import AppKit
import Darwin
import Foundation
import Security

public enum RobloxLaunchError: LocalizedError, Equatable {
    case invalidPlaceID
    case invalidServer
    case invalidURL
    case robloxNotInstalled
    case untrustedRobloxInstallation
    case robloxUpdateRequired
    case robloxUpdateOpened
    case robloxUpdaterOpenFailed
    case robloxUpdateCheckFailed
    case accountAlreadyRunning
    case officialParallelUnavailable
    case unmodifiedParallelUnavailable(String)
    case copyFailed(String)
    case signingFailed(String)
    case openFailed

    public var errorDescription: String? {
        switch self {
        case .invalidPlaceID:
            return "Enter a valid numeric place ID."
        case .invalidServer:
            return "Choose a valid server."
        case .invalidURL:
            return "The Roblox launch link could not be built."
        case .robloxNotInstalled:
            return "Roblox is not installed in Applications."
        case .untrustedRobloxInstallation:
            return "The Roblox app in Applications does not have a valid Roblox Corporation signature. Reinstall Roblox before using parallel launch."
        case .robloxUpdateRequired:
            return "Roblox Player needs an update. Finish any active games and quit Player before opening the updater."
        case .robloxUpdateOpened:
            return "Roblox was opened to check for updates. Let it finish, quit Roblox, then try again. If Roblox still closes or does not update, start a game from roblox.com to update it. No managed copy was started."
        case .robloxUpdaterOpenFailed:
            return "The Roblox installer did not open. Start a game at roblox.com to update Roblox, then try again."
        case .robloxUpdateCheckFailed:
            return "The current Roblox version could not be checked. Check your connection and try again. No managed copy was started."
        case .accountAlreadyRunning:
            return "This account already has a Roblox instance open. Stop it before launching it again."
        case .officialParallelUnavailable:
            return "The official Roblox app did not allow another client. Stop the running client or choose Unmodified Parallel."
        case .unmodifiedParallelUnavailable(let detail):
            return "The unmodified Roblox client could not start. \(detail)"
        case .copyFailed(let detail):
            return "The managed Roblox copy could not be prepared. \(detail)"
        case .signingFailed(let detail):
            return "The managed Roblox copy could not be signed. \(detail)"
        case .openFailed:
            return "macOS could not open the isolated Roblox instance."
        }
    }

    public var blocksLaunchForUpdate: Bool {
        self == .robloxUpdateRequired || self == .robloxUpdateOpened || self == .robloxUpdaterOpenFailed
    }
}

public enum RobloxLaunchMode: String, Codable, CaseIterable, Hashable, Sendable {
    case unmodifiedParallel
    case official
    case modifiedParallel

    public var title: String {
        switch self {
        case .unmodifiedParallel: return "Unmodified Parallel"
        case .official: return "Official Roblox"
        case .modifiedParallel: return "Modified Parallel Fallback"
        }
    }

    public var shortTitle: String {
        switch self {
        case .unmodifiedParallel: return "Unmodified"
        case .official: return "Official"
        case .modifiedParallel: return "Parallel Fallback"
        }
    }

    public var detail: String {
        switch self {
        case .unmodifiedParallel:
            return "Runs byte-identical Roblox copies with Roblox's original signature."
        case .official:
            return "Uses /Applications/Roblox.app without copying, editing, or signing it."
        case .modifiedParallel:
            return "Uses signed managed copies to work around Roblox's one-client limit."
        }
    }
}

public enum RobloxGraphicsSetting: String, Codable, CaseIterable, Hashable, Sendable {
    case unchanged
    case automatic
    case manual
}

public struct RobloxLaunchSettings: Codable, Equatable, Sendable {
    public var graphics: RobloxGraphicsSetting
    public var graphicsQuality: Int
    public var overridesVolume: Bool
    public var volume: Double

    public init(
        graphics: RobloxGraphicsSetting = .unchanged,
        graphicsQuality: Int = 5,
        overridesVolume: Bool = false,
        volume: Double = 0.5
    ) {
        self.graphics = graphics
        self.graphicsQuality = min(max(graphicsQuality, 1), 10)
        self.overridesVolume = overridesVolume
        self.volume = min(max(volume, 0), 1)
    }

    public static let unchanged = RobloxLaunchSettings()

    public var hasOverrides: Bool {
        graphics != .unchanged || overridesVolume
    }
}

public enum RobloxServerTarget: Equatable, Sendable {
    case publicServer
    case job(String)
    case followUser(Int64)
    case privateServer(accessCode: String, linkCode: String)
}

public struct RobloxLaunchURLBuilder: Sendable {
    public init() {}

    public func makeAppURL(ticket: String) throws -> URL {
        let cleanTicket = ticket.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTicket.isEmpty else { throw RobloxLaunchError.invalidURL }
        let raw = "roblox-player:1+launchmode:app+gameinfo:\(cleanTicket)+robloxLocale:en_us+gameLocale:en_us+channel:+LaunchExp:InApp"
        guard let url = URL(string: raw) else { throw RobloxLaunchError.invalidURL }
        return url
    }

    public func makeURL(
        ticket: String,
        placeID: Int64,
        target: RobloxServerTarget = .publicServer,
        trackerID: String = Self.makeTrackerID(),
        launchTime: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws -> URL {
        guard placeID > 0 else { throw RobloxLaunchError.invalidPlaceID }

        let requestURL: String
        switch target {
        case .publicServer:
            requestURL = "https://assetgame.roblox.com/game/PlaceLauncher.ashx?request=RequestGame&browserTrackerId=\(trackerID)&placeId=\(placeID)&isPlayTogetherGame=false"
        case .job(let jobID):
            guard !jobID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw RobloxLaunchError.invalidServer
            }
            requestURL = "https://assetgame.roblox.com/game/PlaceLauncher.ashx?request=RequestGameJob&browserTrackerId=\(trackerID)&placeId=\(placeID)&gameId=\(jobID)&isPlayTogetherGame=false"
        case .followUser(let userID):
            guard userID > 0 else { throw RobloxLaunchError.invalidServer }
            requestURL = "https://assetgame.roblox.com/game/PlaceLauncher.ashx?request=RequestFollowUser&browserTrackerId=\(trackerID)&userId=\(userID)&isPlayTogetherGame=false"
        case .privateServer(let accessCode, let linkCode):
            guard !accessCode.isEmpty, !linkCode.isEmpty else { throw RobloxLaunchError.invalidServer }
            requestURL = "https://assetgame.roblox.com/game/PlaceLauncher.ashx?request=RequestPrivateGame&placeId=\(placeID)&accessCode=\(accessCode)&linkCode=\(linkCode)"
        }

        guard let encodedRequest = requestURL.addingPercentEncoding(withAllowedCharacters: Self.componentAllowed) else {
            throw RobloxLaunchError.invalidURL
        }
        let raw = "roblox-player:1+launchmode:play+gameinfo:\(ticket)+launchtime:\(launchTime)+placelauncherurl:\(encodedRequest)+browsertrackerid:\(trackerID)+robloxLocale:en_us+gameLocale:en_us+channel:+LaunchExp:InApp"
        guard let url = URL(string: raw) else { throw RobloxLaunchError.invalidURL }
        return url
    }

    public static func privateLinkCode(from input: String) -> String? {
        guard let components = URLComponents(string: input),
              isRobloxHost(components.host),
              let value = components.queryItems?.first(where: { $0.name == "privateServerLinkCode" })?.value,
              !value.isEmpty else { return nil }
        return value
    }

    public static func privateServerPlaceID(from input: String) -> Int64? {
        guard privateLinkCode(from: input) != nil else { return nil }
        return RobloxGameReference.placeID(from: input)
    }

    public static func privateShareCode(from input: String) -> String? {
        guard let components = URLComponents(string: input),
              isRobloxHost(components.host),
              ["/share", "/share-links"].contains(components.path.lowercased()),
              components.queryItems?.first(where: { $0.name.lowercased() == "type" })?.value?.lowercased() == "server",
              let value = components.queryItems?.first(where: { $0.name.lowercased() == "code" })?.value,
              !value.isEmpty else { return nil }
        return value
    }

    private static func isRobloxHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "roblox.com" || host.hasSuffix(".roblox.com")
    }

    public static func makeTrackerID() -> String {
        String(format: "%012llu", UInt64.random(in: 100_000_000_000...999_999_999_999))
    }

    private static let componentAllowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
}

public struct ParallelRobloxInstance: Equatable, Sendable {
    public let accountID: UUID
    public let processIdentifier: Int32
    public let applicationURL: URL
}

public protocol ParallelRobloxLaunching: Sendable {
    func launch(
        _ url: URL,
        for accountID: UUID,
        mode: RobloxLaunchMode,
        settings: RobloxLaunchSettings
    ) async throws -> ParallelRobloxInstance
    func runningAccountIDs(from accountIDs: [UUID]) async -> Set<UUID>
    func runningProcessIdentifier(accountID: UUID) async -> Int32?
    func bringToFront(accountID: UUID) async -> Bool
    func checkRobloxVersion(openUpdater: Bool) async throws
    func stop(accountID: UUID) async -> Bool
    func stop(accountIDs: [UUID]) async -> Set<UUID>
    func removeStaleCopies() async
    func removePreparedCopy(accountID: UUID) async
}

public extension ParallelRobloxLaunching {
    func runningProcessIdentifier(accountID: UUID) async -> Int32? { nil }
    func bringToFront(accountID: UUID) async -> Bool { false }

    func checkRobloxVersion(openUpdater: Bool) async throws {
        throw RobloxLaunchError.robloxUpdateCheckFailed
    }

    func stop(accountIDs: [UUID]) async -> Set<UUID> {
        await withTaskGroup(of: (UUID, Bool).self) { group in
            for accountID in accountIDs {
                group.addTask { (accountID, await stop(accountID: accountID)) }
            }
            var stopped = Set<UUID>()
            for await (accountID, didStop) in group where didStop {
                stopped.insert(accountID)
            }
            return stopped
        }
    }
}

private struct CommandFailure: LocalizedError {
    let output: String
    var errorDescription: String? { output.isEmpty ? "The system command failed." : output }
}

private struct ParallelProcessRecord: Codable {
    let processIdentifier: Int32
    let applicationPath: String
}

private struct UnmodifiedCopyManifest: Codable {
    let formatVersion: Int
    let sourceBundleVersion: String
    let sourceCodeDirectoryHash: String
}

public actor ParallelRobloxLauncher {
    public static let officialApplicationURL = URL(fileURLWithPath: "/Applications/Roblox.app", isDirectory: true)
    public static let officialTeamIdentifier = "2CFABCH843"
    public static let officialCodeRequirement = #"identifier "com.roblox.RobloxPlayer" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "2CFABCH843""#
    public static let parallelBundleIdentifier = "io.github.rchase999.RobloxAccountManager.player"
    public static let preparationVersion = 5
    public static let unmodifiedPreparationVersion = 1
    static let managedLaunchArguments = ["-www.roblox.com", ""]

    static func officialVerificationArguments(for applicationURL: URL) -> [String] {
        [
            "--verify", "--deep", "--strict", "--verbose=4",
            "-R=\(officialCodeRequirement)",
            applicationURL.path
        ]
    }

    public static let managedClientSettings: [String: Bool] = [
        "DFFlagEnableMacDesktopNotifications2": false,
        "FFlagEnableMacDesktopNotifications": false,
        "FFlagEnableMacMenuBar": false,
        "FFlagEnableMacMenuBar9": false
    ]

    private let fileManager: FileManager
    private let instancesRoot: URL
    private let versionClient: RobloxAPIClient
    private var officialLaunchInProgress = false
    private var officialUpdateOpening = false
    private var officialUpdateGeneration = 0

    public init(
        fileManager: FileManager = .default,
        instancesRoot: URL? = nil,
        versionClient: RobloxAPIClient = RobloxAPIClient()
    ) {
        self.fileManager = fileManager
        self.versionClient = versionClient
        if let instancesRoot {
            self.instancesRoot = instancesRoot
        } else {
            self.instancesRoot = AccountRepository.defaultDataDirectory(fileManager: fileManager)
                .appendingPathComponent("Instances", isDirectory: true)
        }
    }

    public static func bundleIdentifier(for accountID: UUID) -> String {
        parallelBundleIdentifier
    }

    public static func patchedInfoPlist(
        _ data: Data,
        accountID: UUID,
        sourceBundleVersion: String? = nil
    ) throws -> Data {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard var info = object as? [String: Any] else { throw RobloxLaunchError.copyFailed("Its Info.plist is invalid.") }
        info["CFBundleIdentifier"] = bundleIdentifier(for: accountID)
        info["LSMultipleInstancesProhibited"] = false
        info["CFBundleDisplayName"] = "Roblox Parallel"
        info["RAMPreparationVersion"] = preparationVersion
        if let sourceBundleVersion {
            info["RAMSourceBundleVersion"] = sourceBundleVersion
        }
        return try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    }

    public func launch(
        _ url: URL,
        for accountID: UUID,
        mode: RobloxLaunchMode,
        settings: RobloxLaunchSettings = .unchanged
    ) async throws -> ParallelRobloxInstance {
        try Task.checkCancellation()
        guard fileManager.fileExists(atPath: Self.officialApplicationURL.path) else {
            throw RobloxLaunchError.robloxNotInstalled
        }
        if isRunning(accountID: accountID) { throw RobloxLaunchError.accountAlreadyRunning }

        if mode == .official {
            while officialLaunchInProgress {
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            officialLaunchInProgress = true
        }
        defer {
            if mode == .official { officialLaunchInProgress = false }
        }

        // Even an unmodified official client can start its own installer.
        // Only an explicit updater action may open it, never a game launch.
        try await checkRobloxVersion(openUpdater: false)
        try Task.checkCancellation()
        try ensureManagedRootsAreSafe(for: accountID)
        try verifyOfficialApplication()
        let environment = try prepareIsolatedEnvironment(for: accountID)
        try prepareLaunchSettings(settings, for: accountID)
        let applicationURL: URL
        let openedProcessIdentifier: Int32
        switch mode {
        case .unmodifiedParallel:
            applicationURL = try prepareUnmodifiedCopy(for: accountID)
            openedProcessIdentifier = try await launchUnmodified(
                url,
                for: accountID,
                with: applicationURL,
                environment: environment
            )
        case .official:
            applicationURL = Self.officialApplicationURL
            openedProcessIdentifier = try await Self.open(
                url,
                with: applicationURL,
                environment: environment
            )
        case .modifiedParallel:
            applicationURL = try prepareCopy(for: accountID)
            try Task.checkCancellation()
            // Older Roblox builds used this named semaphore. Current builds may not create it.
            _ = sem_unlink("/RobloxPlayerUniq")
            openedProcessIdentifier = try await launchUnmodified(
                url,
                for: accountID,
                with: applicationURL,
                environment: environment
            )
        }

        let processIdentifier: Int32
        if mode == .official {
            processIdentifier = try await Self.confirmStartedLaunch {
                try await self.resolveOfficialProcessIdentifier(openedProcessIdentifier, excluding: accountID)
            }
        } else {
            processIdentifier = openedProcessIdentifier
        }
        try fileManager.createDirectory(
            at: accountRootURL(for: accountID),
            withIntermediateDirectories: true
        )
        try writeProcessRecord(
            ParallelProcessRecord(
                processIdentifier: processIdentifier,
                applicationPath: applicationURL.standardizedFileURL.path
            ),
            for: accountID
        )
        return ParallelRobloxInstance(
            accountID: accountID,
            processIdentifier: processIdentifier,
            applicationURL: applicationURL
        )
    }

    public func runningAccountIDs(from accountIDs: [UUID]) async -> Set<UUID> {
        guard !accountIDs.isEmpty else { return [] }
        let processes = runningProcessTable()
        let helperPaths = Set(accountIDs.flatMap { managedHelperExecutablePaths(for: $0) })
        await stopManagedHelpers(matching: helperPaths, initialProcesses: processes)
        return Set(accountIDs.filter { isRunning(accountID: $0, processes: processes) })
    }

    public func bringToFront(accountID: UUID) async -> Bool {
        guard let processIdentifier = await runningProcessIdentifier(accountID: accountID),
              let record = validProcessRecord(for: accountID) else { return false }
        return await MainActor.run {
            guard let app = NSRunningApplication(processIdentifier: processIdentifier),
                  app.bundleURL?.standardizedFileURL.path == record.applicationPath else { return false }
            _ = app.unhide()
            return app.activate(options: [.activateAllWindows])
        }
    }

    public func runningProcessIdentifier(accountID: UUID) async -> Int32? {
        guard isRunning(accountID: accountID),
              let record = validProcessRecord(for: accountID),
              recordedProcessIsRunning(record) else { return nil }
        return record.processIdentifier
    }

    public func checkRobloxVersion(openUpdater: Bool) async throws {
        let attempt: (@Sendable () async throws -> Void)?
        if openUpdater {
            attempt = { try await self.openOfficialApplicationForUpdate() }
        } else {
            attempt = nil
        }
        try await verifyCurrentOfficialVersion(at: Self.officialApplicationURL, attemptUpdate: attempt)
    }

    public func stop(accountID: UUID) async -> Bool {
        await stop(accountIDs: [accountID]).contains(accountID)
    }

    public func stop(accountIDs: [UUID]) async -> Set<UUID> {
        let requested = Set(accountIDs)
        guard !requested.isEmpty else { return [] }

        let officialPath = Self.officialApplicationURL.standardizedFileURL.path
        var officialAccountIDs = Set<UUID>()
        var mainProcessByAccount: [UUID: (processIdentifier: Int32, executablePath: String)] = [:]
        var helperPathsByAccount: [UUID: Set<String>] = [:]

        for accountID in requested {
            _ = isRunning(accountID: accountID)
            if readProcessRecord(for: accountID)?.applicationPath == officialPath {
                officialAccountIDs.insert(accountID)
                continue
            }
            if let record = validProcessRecord(for: accountID) {
                mainProcessByAccount[accountID] = (
                    record.processIdentifier,
                    canonicalPath(
                        URL(fileURLWithPath: record.applicationPath, isDirectory: true)
                            .appendingPathComponent("Contents/MacOS/RobloxPlayer")
                            .path
                    )
                )
            } else {
                try? fileManager.removeItem(at: processRecordURL(for: accountID))
            }
            helperPathsByAccount[accountID] = managedHelperExecutablePaths(for: accountID)
        }

        let officialStopped: Bool
        if officialAccountIDs.isEmpty {
            officialStopped = true
        } else {
            officialStopped = await stopOfficialApplications()
        }
        let managedPaths = Set(mainProcessByAccount.values.map(\.executablePath))
            .union(helperPathsByAccount.values.flatMap { $0 })

        for attempt in 0..<6 where !managedPaths.isEmpty {
            var matching = Set(
                runningProcessTable()
                    .filter { managedPaths.contains($0.value) }
                    .keys
            )
            for process in mainProcessByAccount.values
            where executablePath(for: process.processIdentifier) == process.executablePath {
                matching.insert(process.processIdentifier)
            }
            if matching.isEmpty { break }
            let signal = attempt < 2 ? SIGTERM : SIGKILL
            for processIdentifier in matching {
                _ = kill(processIdentifier, signal)
            }
            try? await Task.sleep(nanoseconds: attempt < 2 ? 250_000_000 : 100_000_000)
        }

        let remainingProcesses = runningProcessTable()
        let remainingPaths = Set(remainingProcesses.values)
        var stopped = officialStopped ? officialAccountIDs : []
        for accountID in requested.subtracting(officialAccountIDs) {
            let mainStopped = mainProcessByAccount[accountID].map {
                !remainingPaths.contains($0.executablePath)
            } ?? true
            let helpersStopped = helperPathsByAccount[accountID, default: []].isDisjoint(with: remainingPaths)
            if mainStopped && helpersStopped {
                stopped.insert(accountID)
                try? fileManager.removeItem(at: processRecordURL(for: accountID))
            }
        }
        if officialStopped {
            for accountID in officialAccountIDs {
                try? fileManager.removeItem(at: processRecordURL(for: accountID))
            }
        }
        return stopped
    }

    private func stopOfficialApplications() async -> Bool {
        let paths = Set([
            Self.officialApplicationURL.standardizedFileURL.path,
            Self.officialApplicationURL
                .appendingPathComponent("Contents/MacOS/RobloxMenuBar.app", isDirectory: true)
                .standardizedFileURL.path
        ])

        for _ in 0..<4 {
            let applications = await MainActor.run {
                NSWorkspace.shared.runningApplications.filter { application in
                    guard let path = application.bundleURL?.standardizedFileURL.path else { return false }
                    return paths.contains(path)
                }
            }
            if applications.isEmpty { return true }
            await MainActor.run {
                for application in applications { _ = application.terminate() }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            await MainActor.run {
                for application in applications where !application.isTerminated {
                    _ = application.forceTerminate()
                }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        return await MainActor.run {
            !NSWorkspace.shared.runningApplications.contains { application in
                guard let path = application.bundleURL?.standardizedFileURL.path else { return false }
                return paths.contains(path)
            }
        }
    }

    public func removeStaleCopies() async {
        guard let directories = try? fileManager.contentsOfDirectory(
            at: instancesRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }
        for directory in directories {
            guard let accountID = UUID(uuidString: directory.lastPathComponent) else { continue }
            if !isRunning(accountID: accountID) {
                try? fileManager.removeItem(at: processRecordURL(for: accountID))
            }
        }
    }

    public func removePreparedCopy(accountID: UUID) async {
        guard !isRunning(accountID: accountID) else { return }
        try? removeOwnedItem(accountRootURL(for: accountID))
    }

    private func isRunning(accountID: UUID, processes: [Int32: String]? = nil) -> Bool {
        guard let record = validProcessRecord(for: accountID) else { return false }
        if recordedProcessIsRunning(record) { return true }
        if record.applicationPath != Self.officialApplicationURL.standardizedFileURL.path {
            let appURL = URL(fileURLWithPath: record.applicationPath, isDirectory: true)
            let executable = canonicalPath(appURL.appendingPathComponent("Contents/MacOS/RobloxPlayer").path)
            if let hash = try? codeDirectoryHash(at: appURL),
               let replacement = (processes ?? runningProcessTable()).filter({ $0.value == executable })
                .map(\.key).first(where: { liveCodeDirectoryHash(for: $0) == hash.lowercased() }) {
                try? writeProcessRecord(ParallelProcessRecord(processIdentifier: replacement, applicationPath: record.applicationPath), for: accountID)
                return true
            }
        }
        try? fileManager.removeItem(at: processRecordURL(for: accountID))
        return false
    }

    private func validProcessRecord(for accountID: UUID) -> ParallelProcessRecord? {
        guard let record = readProcessRecord(for: accountID) else { return nil }
        let officialPath = Self.officialApplicationURL.standardizedFileURL.path
        let managedPath = copyURL(for: accountID).standardizedFileURL.path
        let unmodifiedPath = unmodifiedCopyURL(for: accountID).standardizedFileURL.path
        guard record.applicationPath == officialPath
            || record.applicationPath == managedPath
            || record.applicationPath == unmodifiedPath else {
            try? fileManager.removeItem(at: processRecordURL(for: accountID))
            return nil
        }
        return record
    }

    private func recordedProcessIsRunning(_ record: ParallelProcessRecord) -> Bool {
        let expectedExecutable = URL(fileURLWithPath: record.applicationPath, isDirectory: true)
            .appendingPathComponent("Contents/MacOS/RobloxPlayer")
            .path
        let canonicalExecutable = canonicalPath(expectedExecutable)
        return executablePath(for: record.processIdentifier) == canonicalExecutable
    }

    private func executablePath(for processIdentifier: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(processIdentifier, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return canonicalPath(String(cString: buffer))
    }

    private func runningProcessTable() -> [Int32: String] {
        (try? checkedRunningProcessTable()) ?? [:]
    }

    private func checkedRunningProcessTable() throws -> [Int32: String] {
        let output = try run(
            executable: URL(fileURLWithPath: "/bin/ps"),
            arguments: ["-axo", "pid=,stat=,comm="]
        )
        var table: [Int32: String] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(maxSplits: 2, whereSeparator: { $0.isWhitespace })
            guard fields.count == 3,
                  let processIdentifier = Int32(fields[0]),
                  !fields[1].hasPrefix("Z") else { continue }
            let path = String(fields[2]).trimmingCharacters(in: .whitespaces)
            table[processIdentifier] = canonicalPath(path)
        }
        return table
    }

    private func canonicalPath(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func recordedProcessIdentifiers(excluding accountID: UUID) async -> Set<Int32> {
        guard let directories = try? fileManager.contentsOfDirectory(
            at: instancesRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var result = Set<Int32>()
        for directory in directories {
            guard let otherID = UUID(uuidString: directory.lastPathComponent),
                  otherID != accountID,
                  let record = validProcessRecord(for: otherID),
                  recordedProcessIsRunning(record) else { continue }
            result.insert(record.processIdentifier)
        }
        return result
    }

    private func resolveOfficialProcessIdentifier(
        _ openedProcessIdentifier: Int32,
        excluding accountID: UUID
    ) async throws -> Int32 {
        let officialPath = Self.officialApplicationURL.standardizedFileURL.path
        let recorded = await recordedProcessIdentifiers(excluding: accountID)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        var stableProcessIdentifier: Int32?
        var stableSamples = 0

        for _ in 0..<35 {
            let candidates = await MainActor.run {
                NSWorkspace.shared.runningApplications.filter { application in
                    !application.isTerminated
                        && application.bundleURL?.standardizedFileURL.path == officialPath
                }
            }
            let candidate = candidates.first(where: {
                $0.processIdentifier == openedProcessIdentifier && !recorded.contains($0.processIdentifier)
            }) ?? candidates
                .filter({ !recorded.contains($0.processIdentifier) })
                .max(by: { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) })

            if let candidate {
                if stableProcessIdentifier == candidate.processIdentifier {
                    stableSamples += 1
                } else {
                    stableProcessIdentifier = candidate.processIdentifier
                    stableSamples = 1
                }
                if stableSamples >= 10 { return candidate.processIdentifier }
            } else {
                stableProcessIdentifier = nil
                stableSamples = 0
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        throw RobloxLaunchError.officialParallelUnavailable
    }

    private func prepareCopy(for accountID: UUID) throws -> URL {
        try fileManager.createDirectory(at: instancesRoot, withIntermediateDirectories: true)
        let accountRoot = accountRootURL(for: accountID)
        let copyURL = copyURL(for: accountID)
        let sourceVersion = try bundleVersion(at: Self.officialApplicationURL)

        // The modified fallback is rebuilt for every launch. A reusable, writable
        // copy could be replaced between launches and receive a fresh account ticket.
        try removeOwnedItem(copyURL)
        try fileManager.createDirectory(at: accountRoot, withIntermediateDirectories: true)

        do {
            try run(
                executable: URL(fileURLWithPath: "/bin/cp"),
                arguments: ["-cR", Self.officialApplicationURL.path, copyURL.path]
            )
            let infoURL = copyURL.appendingPathComponent("Contents/Info.plist")
            let patched = try Self.patchedInfoPlist(
                Data(contentsOf: infoURL),
                accountID: accountID,
                sourceBundleVersion: sourceVersion
            )
            try patched.write(to: infoURL, options: .atomic)
            try writeManagedClientSettings(to: copyURL)
            try removeManagedMenuBarHelper(from: copyURL)
        } catch let error as RobloxLaunchError {
            try? removeOwnedItem(copyURL)
            throw error
        } catch {
            try? removeOwnedItem(copyURL)
            throw RobloxLaunchError.copyFailed(error.localizedDescription)
        }

        do {
            let identity = codeSigningIdentity()
            try run(
                executable: URL(fileURLWithPath: "/usr/bin/codesign"),
                arguments: [
                    "--force",
                    "--deep",
                    "--preserve-metadata=entitlements,flags,runtime",
                    "--timestamp=none",
                    "--sign",
                    identity,
                    copyURL.path
                ]
            )
        } catch {
            try? removeOwnedItem(copyURL)
            throw RobloxLaunchError.signingFailed(error.localizedDescription)
        }
        return copyURL
    }

    private func prepareUnmodifiedCopy(for accountID: UUID) throws -> URL {
        try fileManager.createDirectory(at: instancesRoot, withIntermediateDirectories: true)
        let destinationRoot = unmodifiedRootURL(for: accountID)
        let destination = unmodifiedCopyURL(for: accountID)
        let sourceVersion = try bundleVersion(at: Self.officialApplicationURL)
        let sourceHash = try codeDirectoryHash(at: Self.officialApplicationURL)

        if unmodifiedCopyIsCurrent(
            destination,
            sourceVersion: sourceVersion,
            sourceHash: sourceHash
        ) {
            return destination
        }

        try removeOwnedItem(destinationRoot)
        try fileManager.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        do {
            try run(
                executable: URL(fileURLWithPath: "/bin/cp"),
                arguments: ["-cR", Self.officialApplicationURL.path, destination.path]
            )
            try verifyByteIdenticalCopy(destination)
            try writeUnmodifiedManifest(
                UnmodifiedCopyManifest(
                    formatVersion: Self.unmodifiedPreparationVersion,
                    sourceBundleVersion: sourceVersion,
                    sourceCodeDirectoryHash: sourceHash
                ),
                for: accountID
            )
        } catch let error as RobloxLaunchError {
            try? removeOwnedItem(destinationRoot)
            throw error
        } catch {
            try? removeOwnedItem(destinationRoot)
            throw RobloxLaunchError.copyFailed(error.localizedDescription)
        }
        return destination
    }

    private func unmodifiedCopyIsCurrent(
        _ copyURL: URL,
        sourceVersion: String,
        sourceHash: String
    ) -> Bool {
        guard let data = try? Data(contentsOf: unmodifiedManifestURL(for: copyURL)),
              let manifest = try? JSONDecoder().decode(UnmodifiedCopyManifest.self, from: data),
              manifest.formatVersion == Self.unmodifiedPreparationVersion,
              manifest.sourceBundleVersion == sourceVersion,
              manifest.sourceCodeDirectoryHash == sourceHash else { return false }
        do {
            try verifyByteIdenticalCopy(copyURL)
            return true
        } catch {
            return false
        }
    }

    private func verifyByteIdenticalCopy(_ copyURL: URL) throws {
        do {
            try run(
                executable: URL(fileURLWithPath: "/usr/bin/diff"),
                arguments: ["-qr", Self.officialApplicationURL.path, copyURL.path]
            )
            try run(
                executable: URL(fileURLWithPath: "/usr/bin/codesign"),
                arguments: Self.officialVerificationArguments(for: copyURL)
            )
            let sourceHash = try codeDirectoryHash(at: Self.officialApplicationURL)
            let copyHash = try codeDirectoryHash(at: copyURL)
            guard sourceHash == copyHash else {
                throw RobloxLaunchError.copyFailed("The copy does not have the official Roblox code hash.")
            }
        } catch let error as RobloxLaunchError {
            throw error
        } catch {
            throw RobloxLaunchError.copyFailed("The copy differs from the installed Roblox app or its original signature is invalid.")
        }
    }

    private func writeUnmodifiedManifest(_ manifest: UnmodifiedCopyManifest, for accountID: UUID) throws {
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: unmodifiedManifestURL(for: accountID), options: .atomic)
    }

    private func launchUnmodified(
        _ url: URL,
        for accountID: UUID,
        with applicationURL: URL,
        environment: [String: String]
    ) async throws -> Int32 {
        let executableURL = applicationURL.appendingPathComponent("Contents/MacOS/RobloxPlayer")
        guard fileManager.isExecutableFile(atPath: executableURL.path) else {
            throw RobloxLaunchError.unmodifiedParallelUnavailable("The RobloxPlayer executable is missing.")
        }

        let expectedExecutablePath = canonicalPath(executableURL.path)
        let expectedCodeHash = try codeDirectoryHash(at: applicationURL)
        let existingProcessIdentifiers = Set(
            runningProcessTable().compactMap { processIdentifier, path in
                path == expectedExecutablePath ? processIdentifier : nil
            }
        )
        let process = Process()
        process.executableURL = executableURL
        // The argument-domain preference applies only to this child, not Roblox's saved channel.
        process.arguments = Self.managedLaunchArguments
        process.currentDirectoryURL = executableURL.deletingLastPathComponent()
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try Self.startManagedProcess(process)

        let processIdentifier = process.processIdentifier
        do {
            return try await Self.confirmStartedLaunch {
                try await self.verifyRunningProcess(
                    processIdentifier,
                    executablePath: expectedExecutablePath,
                    codeDirectoryHash: expectedCodeHash
                )
                try await self.sendLaunchURL(url, to: processIdentifier)
                return try await self.resolveUnmodifiedProcess(
                    executablePath: expectedExecutablePath,
                    excluding: existingProcessIdentifiers
                )
            }
        } catch {
            for candidate in runningProcessTable() where candidate.value == expectedExecutablePath
                && !existingProcessIdentifiers.contains(candidate.key) {
                _ = kill(candidate.key, SIGTERM)
            }
            await stopManagedHelpers(matching: managedHelperExecutablePaths(for: accountID))
            if let launchError = error as? RobloxLaunchError { throw launchError }
            throw RobloxLaunchError.unmodifiedParallelUnavailable(error.localizedDescription)
        }
    }

    static func startManagedProcess(_ process: Process) throws {
        try Task.checkCancellation()
        do {
            try process.run()
        } catch {
            throw RobloxLaunchError.unmodifiedParallelUnavailable("macOS could not start the exact app copy.")
        }
    }

    // Once macOS starts the client, finish its handshake and identify the process
    // even if a selection change cancels the retry. An independent task keeps
    // polling delays intact and prevents cancellation from triggering cleanup.
    static func confirmStartedLaunch(_ confirm: @escaping @Sendable () async throws -> Int32) async throws -> Int32 {
        try await Task { try await confirm() }.value
    }

    private func sendLaunchURL(_ url: URL, to processIdentifier: Int32) async throws {
        let target = NSAppleEventDescriptor(processIdentifier: processIdentifier)
        let event = NSAppleEventDescriptor(
            eventClass: 0x4755524C,
            eventID: 0x4755524C,
            targetDescriptor: target,
            returnID: -1,
            transactionID: 0
        )
        event.setParam(
            NSAppleEventDescriptor(string: url.absoluteString),
            forKeyword: 0x2D2D2D2D
        )

        var lastError: Error?
        for _ in 0..<20 {
            guard kill(processIdentifier, 0) == 0 else {
                throw RobloxLaunchError.unmodifiedParallelUnavailable("Roblox closed before it received the launch request.")
            }
            do {
                _ = try event.sendEvent(options: .noReply, timeout: 2)
                return
            } catch {
                lastError = error
                try await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        throw RobloxLaunchError.unmodifiedParallelUnavailable(
            lastError?.localizedDescription ?? "Roblox did not accept the launch request."
        )
    }

    private func verifyRunningProcess(
        _ processIdentifier: Int32,
        executablePath: String,
        codeDirectoryHash expectedHash: String
    ) async throws {
        for _ in 0..<20 {
            if self.executablePath(for: processIdentifier) == executablePath,
               liveCodeDirectoryHash(for: processIdentifier) == expectedHash.lowercased() {
                return
            }
            guard kill(processIdentifier, 0) == 0 else { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw RobloxLaunchError.unmodifiedParallelUnavailable(
            "The started Roblox process did not match the verified app copy."
        )
    }

    private func liveCodeDirectoryHash(for processIdentifier: Int32) -> String? {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid as String: processIdentifier]
        guard SecCodeCopyGuestWithAttributes(
            nil,
            attributes as CFDictionary,
            SecCSFlags(),
            &code
        ) == errSecSuccess,
        let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess,
              let staticCode else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &information
        ) == errSecSuccess,
        let values = information as? [CFString: Any],
        let hash = values[kSecCodeInfoUnique] as? Data else { return nil }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    private func resolveUnmodifiedProcess(
        executablePath: String,
        excluding existingProcessIdentifiers: Set<Int32>
    ) async throws -> Int32 {
        var stableProcessIdentifier: Int32?
        var stableSamples = 0
        for _ in 0..<50 {
            let candidates = runningProcessTable()
                .filter { $0.value == executablePath && !existingProcessIdentifiers.contains($0.key) }
                .map(\.key)
            let candidate = candidates.max()
            if candidate == stableProcessIdentifier, candidate != nil {
                stableSamples += 1
                if stableSamples >= 8 { return candidate! }
            } else {
                stableProcessIdentifier = candidate
                stableSamples = candidate == nil ? 0 : 1
            }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        throw RobloxLaunchError.unmodifiedParallelUnavailable("Roblox did not remain open after launch.")
    }

    private func writeManagedClientSettings(to copyURL: URL) throws {
        let settingsDirectory = copyURL
            .appendingPathComponent("Contents/MacOS/ClientSettings", isDirectory: true)
        try fileManager.createDirectory(at: settingsDirectory, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(
            withJSONObject: Self.managedClientSettings,
            options: [.prettyPrinted, .sortedKeys]
        )
        try data.write(
            to: settingsDirectory.appendingPathComponent("ClientAppSettings.json"),
            options: .atomic
        )
    }

    private func removeManagedMenuBarHelper(from copyURL: URL) throws {
        let helperURL = menuBarHelperURL(in: copyURL)
        if fileManager.fileExists(atPath: helperURL.path) {
            try fileManager.removeItem(at: helperURL)
        }
    }

    private func menuBarHelperURL(in copyURL: URL) -> URL {
        copyURL.appendingPathComponent(
            "Contents/MacOS/RobloxMenuBar.app",
            isDirectory: true
        )
    }

    private func bundleVersion(at applicationURL: URL) throws -> String {
        let infoURL = applicationURL.appendingPathComponent("Contents/Info.plist")
        let data = try Data(contentsOf: infoURL)
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let info = object as? [String: Any],
              let version = info["CFBundleVersion"] as? String,
              !version.isEmpty else {
            throw RobloxLaunchError.copyFailed("The installed Roblox version could not be read.")
        }
        return version
    }

    private func codeSigningIdentity() -> String {
        guard let output = try? run(
            executable: URL(fileURLWithPath: "/usr/bin/security"),
            arguments: ["find-identity", "-v", "-p", "codesigning"]
        ) else { return "-" }

        let preferredLabels = ["Developer ID Application", "Apple Development", "Mac Developer"]
        for label in preferredLabels {
            for line in output.split(separator: "\n") where line.contains(label) {
                let fields = line.split(whereSeparator: { $0.isWhitespace })
                if fields.count >= 2, fields[1].count == 40 {
                    return String(fields[1])
                }
            }
        }
        return "-"
    }

    private func accountRootURL(for accountID: UUID) -> URL {
        instancesRoot.appendingPathComponent(accountID.uuidString, isDirectory: true)
    }

    static func isolatedHomeURL(instancesRoot: URL, accountID: UUID) -> URL {
        instancesRoot
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
            .appendingPathComponent("Home", isDirectory: true)
    }

    func prepareIsolatedEnvironment(for accountID: UUID) throws -> [String: String] {
        let homeURL = Self.isolatedHomeURL(instancesRoot: instancesRoot, accountID: accountID)
        let temporaryURL = homeURL.appendingPathComponent("Library/Caches/TemporaryItems", isDirectory: true)
        let keychainsURL = homeURL.appendingPathComponent("Library/Keychains", isDirectory: true)
        let requiredDirectories = [
            homeURL,
            homeURL.appendingPathComponent("Library", isDirectory: true),
            homeURL.appendingPathComponent("Library/Application Support", isDirectory: true),
            homeURL.appendingPathComponent("Library/Caches", isDirectory: true),
            homeURL.appendingPathComponent("Library/HTTPStorages", isDirectory: true),
            homeURL.appendingPathComponent("Library/Logs", isDirectory: true),
            homeURL.appendingPathComponent("Library/Preferences", isDirectory: true),
            homeURL.appendingPathComponent("Library/Roblox", isDirectory: true),
            homeURL.appendingPathComponent("Library/WebKit", isDirectory: true),
            keychainsURL,
            temporaryURL
        ]
        for directory in requiredDirectories {
            try rejectSymbolicLinksInManagedPath(through: directory)
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try rejectSymbolicLinksInManagedPath(through: directory)
        }

        let environment = Self.sanitizedChildEnvironment(
            parent: ProcessInfo.processInfo.environment,
            homeURL: homeURL,
            temporaryURL: temporaryURL
        )
        try prepareIsolatedKeychain(at: keychainsURL, environment: environment)
        return environment
    }

    func prepareLaunchSettings(_ settings: RobloxLaunchSettings, for accountID: UUID) throws {
        guard settings.hasOverrides else { return }
        let robloxSettingsDirectory = Self.isolatedHomeURL(instancesRoot: instancesRoot, accountID: accountID)
            .appendingPathComponent("Library/Roblox", isDirectory: true)
        let settingsURL = robloxSettingsDirectory.appendingPathComponent("GlobalBasicSettings_13.xml")

        do {
            try rejectSymbolicLinksInManagedPath(through: robloxSettingsDirectory)
            try rejectSymbolicLink(at: settingsURL)
            try fileManager.createDirectory(at: robloxSettingsDirectory, withIntermediateDirectories: true)
            try rejectSymbolicLinksInManagedPath(through: robloxSettingsDirectory)
            let document = if fileManager.fileExists(atPath: settingsURL.path) {
                try XMLDocument(data: Data(contentsOf: settingsURL), options: .nodePreserveAll)
            } else {
                try XMLDocument(xmlString: Self.defaultUserSettingsXML, options: .nodePreserveAll)
            }
            guard let properties = try document.nodes(
                forXPath: "/roblox/Item[@class='UserGameSettings']/Properties"
            ).first as? XMLElement else {
                throw RobloxLaunchError.copyFailed("The Roblox settings file has an unsupported format.")
            }

            switch settings.graphics {
            case .unchanged:
                break
            case .automatic:
                Self.setXMLSetting("SavedQualityLevel", type: "token", value: "0", in: properties)
            case .manual:
                let quality = min(max(settings.graphicsQuality, 1), 10)
                Self.setXMLSetting("SavedQualityLevel", type: "token", value: String(quality), in: properties)
            }
            if settings.overridesVolume {
                let volume = min(max(settings.volume, 0), 1)
                Self.setXMLSetting("MasterVolume", type: "float", value: String(volume), in: properties)
            }

            try document.xmlData(options: .nodePrettyPrint).write(to: settingsURL, options: .atomic)
            try rejectSymbolicLink(at: settingsURL)
        } catch let error as RobloxLaunchError {
            throw error
        } catch {
            throw RobloxLaunchError.copyFailed("The Roblox graphics and volume settings could not be saved. \(error.localizedDescription)")
        }
    }

    private static func setXMLSetting(
        _ name: String,
        type: String,
        value: String,
        in properties: XMLElement
    ) {
        if let element = properties.children?
            .compactMap({ $0 as? XMLElement })
            .first(where: { $0.attribute(forName: "name")?.stringValue == name }) {
            element.name = type
            element.stringValue = value
            return
        }
        let element = XMLElement(name: type, stringValue: value)
        let attribute = XMLNode(kind: .attribute)
        attribute.name = "name"
        attribute.stringValue = name
        element.addAttribute(attribute)
        properties.addChild(element)
    }

    private static let defaultUserSettingsXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <roblox version="4">
      <External>null</External>
      <External>nil</External>
      <Item class="UserGameSettings" referent="RBX0">
        <Properties>
          <string name="Name">GameSettings</string>
        </Properties>
      </Item>
    </roblox>
    """

    private func prepareIsolatedKeychain(
        at keychainsURL: URL,
        environment: [String: String]
    ) throws {
        let keychainURL = keychainsURL.appendingPathComponent("login.keychain-db")
        let oneTimePassword = UUID().uuidString + UUID().uuidString
        do {
            // File deletion alone can leave Keychain Services holding the old name.
            try removePrivateKeychain(at: keychainURL)
            try removeOwnedItem(keychainsURL)
            try fileManager.createDirectory(at: keychainsURL, withIntermediateDirectories: true)
            try createKeychain(at: keychainURL, password: oneTimePassword)
            try run(
                executable: URL(fileURLWithPath: "/usr/bin/security"),
                arguments: ["set-keychain-settings", keychainURL.path],
                environment: environment
            )
            for arguments in [
                ["default-keychain", "-d", "user", "-s", keychainURL.path],
                ["list-keychains", "-d", "user", "-s", keychainURL.path]
            ] {
                try run(
                    executable: URL(fileURLWithPath: "/usr/bin/security"),
                    arguments: arguments,
                    environment: environment
                )
            }
        } catch {
            throw RobloxLaunchError.copyFailed(
                "The private Keychain for this Roblox account could not be prepared. \(error.localizedDescription)"
            )
        }
    }

    private func removePrivateKeychain(at url: URL) throws {
        try rejectSymbolicLinksInManagedPath(through: url)
        var keychain: SecKeychain?
        var status = SecKeychainOpen(url.path, &keychain)
        if status == errSecSuccess, let keychain {
            status = SecKeychainDelete(keychain)
        }
        guard status == errSecSuccess || status == errSecNoSuchKeychain else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Private Keychain cleanup failed."]
            )
        }
    }

    private func createKeychain(at url: URL, password: String) throws {
        let passwordData = Data(password.utf8)
        var keychain: SecKeychain?
        let createStatus = url.path.withCString { pathPointer in
            passwordData.withUnsafeBytes { passwordBytes in
                SecKeychainCreate(
                    pathPointer,
                    UInt32(passwordBytes.count),
                    passwordBytes.baseAddress,
                    false,
                    nil,
                    &keychain
                )
            }
        }
        guard createStatus == errSecSuccess, keychain != nil else {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(createStatus),
                userInfo: [NSLocalizedDescriptionKey: SecCopyErrorMessageString(createStatus, nil) as String? ?? "Keychain creation failed."]
            )
        }
    }

    static func sanitizedChildEnvironment(
        parent: [String: String],
        homeURL: URL,
        temporaryURL: URL
    ) -> [String: String] {
        var environment: [String: String] = [
            "HOME": homeURL.path,
            "CFFIXED_USER_HOME": homeURL.path,
            "TMPDIR": temporaryURL.path + "/",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"
        ]
        for key in ["LANG", "LC_ALL", "LC_CTYPE", "LC_MESSAGES", "TZ"] {
            if let value = parent[key], !value.isEmpty {
                environment[key] = value
            }
        }
        return environment
    }

    private func copyURL(for accountID: UUID) -> URL {
        accountRootURL(for: accountID).appendingPathComponent("Roblox.app", isDirectory: true)
    }

    private func unmodifiedRootURL(for accountID: UUID) -> URL {
        accountRootURL(for: accountID).appendingPathComponent("Unmodified", isDirectory: true)
    }

    private func unmodifiedCopyURL(for accountID: UUID) -> URL {
        unmodifiedRootURL(for: accountID).appendingPathComponent("Roblox.app", isDirectory: true)
    }

    private func unmodifiedManifestURL(for accountID: UUID) -> URL {
        unmodifiedRootURL(for: accountID).appendingPathComponent("Manifest.json")
    }

    private func unmodifiedManifestURL(for copyURL: URL) -> URL {
        copyURL.deletingLastPathComponent().appendingPathComponent("Manifest.json")
    }

    private func processRecordURL(for accountID: UUID) -> URL {
        accountRootURL(for: accountID).appendingPathComponent("Process.json")
    }

    private func writeProcessRecord(_ record: ParallelProcessRecord, for accountID: UUID) throws {
        try JSONEncoder().encode(record).write(to: processRecordURL(for: accountID), options: .atomic)
    }

    private func readProcessRecord(for accountID: UUID) -> ParallelProcessRecord? {
        let url = processRecordURL(for: accountID)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ParallelProcessRecord.self, from: data)
    }

    private func verifyOfficialApplication() throws {
        do {
            try run(
                executable: URL(fileURLWithPath: "/usr/bin/codesign"),
                arguments: Self.officialVerificationArguments(for: Self.officialApplicationURL)
            )
        } catch let error as RobloxLaunchError {
            throw error
        } catch {
            throw RobloxLaunchError.untrustedRobloxInstallation
        }
    }

    func verifyCurrentOfficialVersion(
        at applicationURL: URL,
        attemptUpdate: (@Sendable () async throws -> Void)? = nil
    ) async throws {
        try Task.checkCancellation()
        guard fileManager.fileExists(atPath: applicationURL.path) else {
            throw RobloxLaunchError.robloxNotInstalled
        }
        let updateGeneration = officialUpdateGeneration
        let currentVersion: String
        do {
            currentVersion = try await versionClient.currentMacPlayerVersion()
        } catch {
            try Task.checkCancellation()
            throw RobloxLaunchError.robloxUpdateCheckFailed
        }
        try Task.checkCancellation()
        // Read after the request in case the main app finished an update while waiting.
        let data = try Data(contentsOf: applicationURL.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        guard let installedVersion = info?["CFBundleShortVersionString"] as? String,
              installedVersion.range(of: #"^[0-9]+(?:\.[0-9]+){3}\z"#, options: .regularExpression) != nil else {
            throw RobloxLaunchError.copyFailed("The installed Roblox version could not be read.")
        }
        guard installedVersion == currentVersion else {
            guard let attemptUpdate else { throw RobloxLaunchError.robloxUpdateRequired }
            while officialUpdateOpening {
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            try Task.checkCancellation()
            if updateGeneration == officialUpdateGeneration {
                officialUpdateOpening = true
                defer { officialUpdateOpening = false }
                try await attemptUpdate()
                officialUpdateGeneration += 1
            }
            throw RobloxLaunchError.robloxUpdateOpened
        }
    }

    private func openOfficialApplicationForUpdate() async throws {
        try verifyOfficialApplication()
        try verifyRobloxIsStoppedForUpdate()
        try await Self.openInstaller()
    }

    @MainActor
    private static func openInstaller() async throws {
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            NSWorkspace.shared.openApplication(
                at: officialApplicationURL.appendingPathComponent("Contents/MacOS/RobloxPlayerInstaller.app"),
                configuration: officialUpdateConfiguration()
            ) { application, error in
                if error != nil || application == nil {
                    continuation.resume(throwing: RobloxLaunchError.robloxUpdaterOpenFailed)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    @MainActor
    static func officialUpdateConfiguration() -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.allowsRunningApplicationSubstitution = false
        configuration.addsToRecentItems = false
        configuration.activates = true
        configuration.arguments = ["-RobloxChannel", "production"]
        return configuration
    }

    func verifyRobloxIsStoppedForUpdate() throws {
        try Self.verifyRobloxIsStoppedForUpdate(processes: checkedRunningProcessTable())
    }

    static func verifyRobloxIsStoppedForUpdate(processes: [Int32: String]) throws {
        // The official app is shared. Another Mac user can have Player open
        // from their own managed directory, outside this user's instances root.
        let officialExecutable = officialApplicationURL.appendingPathComponent("Contents/MacOS/RobloxPlayer")
            .resolvingSymlinksInPath().standardizedFileURL.path
        let hasRunningPlayer = processes.values.contains { path in
            path == officialExecutable || URL(fileURLWithPath: path).lastPathComponent == "RobloxPlayer"
        }
        guard !hasRunningPlayer else { throw RobloxLaunchError.robloxUpdateRequired }
    }

    private func codeSigningDetails(at applicationURL: URL) throws -> String {
        try run(
            executable: URL(fileURLWithPath: "/usr/bin/codesign"),
            arguments: ["-d", "--verbose=4", applicationURL.path]
        )
    }

    private func codeDirectoryHash(at applicationURL: URL) throws -> String {
        let details = try codeSigningDetails(at: applicationURL)
        guard let line = details.split(separator: "\n").first(where: { $0.hasPrefix("CDHash=") }) else {
            throw RobloxLaunchError.untrustedRobloxInstallation
        }
        return String(line.dropFirst("CDHash=".count))
    }

    private func stopManagedHelpers(
        matching helperExecutables: Set<String>,
        initialProcesses: [Int32: String]? = nil
    ) async {
        var processes = initialProcesses ?? runningProcessTable()
        for attempt in 0..<6 {
            let matching = processes.filter { helperExecutables.contains($0.value) }
            if matching.isEmpty { return }
            let signal = attempt < 3 ? SIGTERM : SIGKILL
            for (processIdentifier, path) in matching where executablePath(for: processIdentifier) == path {
                _ = kill(processIdentifier, signal)
            }
            do { try await Task.sleep(for: .milliseconds(250)) }
            catch { return }
            processes = runningProcessTable()
        }
    }

    private func managedHelperExecutablePaths(for accountID: UUID) -> Set<String> {
        Set([
            copyURL(for: accountID),
            unmodifiedCopyURL(for: accountID)
        ].flatMap { applicationURL in
            ["RobloxMenuBar", "RobloxPlayerInstaller"].map { name in
                canonicalPath(applicationURL.appendingPathComponent(
                    "Contents/MacOS/\(name).app/Contents/MacOS/\(name)"
                ).path)
            }
        })
    }

    @discardableResult
    private func run(executable: URL, arguments: [String]) throws -> String {
        try Self.collectCommandOutput(executable: executable, arguments: arguments)
    }

    @discardableResult
    private func run(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        standardInput: String? = nil
    ) throws -> String {
        let process = Process()
        let outputPipe = Pipe()
        let inputPipe = standardInput == nil ? nil : Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        process.standardInput = inputPipe
        try process.run()
        if let standardInput, let inputPipe {
            inputPipe.fileHandleForWriting.write(Data(standardInput.utf8))
            try? inputPipe.fileHandleForWriting.close()
        }
        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw CommandFailure(output: output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }

    nonisolated static func collectCommandOutput(executable: URL, arguments: [String]) throws -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw CommandFailure(output: output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output
    }

    @MainActor
    static func open(
        _ url: URL,
        with applicationURL: URL,
        environment: [String: String]
    ) async throws -> Int32 {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.allowsRunningApplicationSubstitution = false
        configuration.addsToRecentItems = false
        configuration.activates = true
        configuration.environment = environment
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.open(
                [url],
                withApplicationAt: applicationURL,
                configuration: configuration
            ) { application, error in
                if let application, error == nil {
                    continuation.resume(returning: application.processIdentifier)
                } else {
                    continuation.resume(throwing: RobloxLaunchError.openFailed)
                }
            }
        }
    }

    private func removeOwnedItem(_ url: URL) throws {
        let root = instancesRoot.standardizedFileURL.path + "/"
        let candidate = url.standardizedFileURL.path
        guard candidate.hasPrefix(root) else {
            throw RobloxLaunchError.copyFailed("The instance path was outside the managed app data.")
        }
        try rejectSymbolicLinksInManagedPath(through: url)
        if fileManager.fileExists(atPath: candidate) {
            try fileManager.removeItem(at: url)
        }
    }

    private func ensureManagedRootsAreSafe(for accountID: UUID) throws {
        try rejectSymbolicLink(at: instancesRoot)
        try fileManager.createDirectory(at: instancesRoot, withIntermediateDirectories: true)
        try rejectSymbolicLink(at: instancesRoot)
        try rejectSymbolicLink(at: accountRootURL(for: accountID))
    }

    private func rejectSymbolicLinksInManagedPath(through target: URL) throws {
        let root = instancesRoot.standardizedFileURL
        let target = target.standardizedFileURL
        let rootPath = root.path
        let targetPath = target.path
        guard targetPath == rootPath || targetPath.hasPrefix(rootPath + "/") else {
            throw RobloxLaunchError.copyFailed("The instance path was outside the managed app data.")
        }
        try rejectSymbolicLink(at: root)
        var current = root
        for component in targetPath.dropFirst(rootPath.count).split(separator: "/") {
            current.appendPathComponent(String(component))
            try rejectSymbolicLink(at: current)
        }
    }

    private func rejectSymbolicLink(at url: URL) throws {
        guard fileManager.fileExists(atPath: url.path) else { return }
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true else {
            throw RobloxLaunchError.copyFailed("The managed app data path contains a symbolic link.")
        }
    }
}

extension ParallelRobloxLauncher: ParallelRobloxLaunching {}
