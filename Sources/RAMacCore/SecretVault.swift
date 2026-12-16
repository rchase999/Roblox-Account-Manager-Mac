import Darwin
import Foundation
import Security

public protocol SecretVault: Sendable {
    func save(_ secret: String, for accountID: UUID) throws
    func read(for accountID: UUID) throws -> String?
    func delete(for accountID: UUID) throws
    func savePrivateServerCapabilities(_ capabilities: [String: String]) throws
    func readPrivateServerCapabilities() throws -> [String: String]
    func importPrivateServerCapabilities(_ additions: [String: String], receipt: UUID) throws
}

enum ImportedCapabilities {
    static let receiptKey = "private-server:import-receipt"

    static func merge(_ additions: [String: String], receipt: UUID, into values: inout [String: String]) throws {
        for (key, value) in additions {
            let parts = key.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 3, parts[0] == "private-server",
                  parts[1] == "account" || parts[1] == "launch-set",
                  UUID(uuidString: String(parts[2])) != nil, values[key] == nil
            else { throw MetadataImportTransaction.ImportError.changed }
            values[key] = value
        }
        values[receiptKey] = receipt.uuidString
    }
}

public extension SecretVault {
    // For single-owner stores. Shared vaults must merge inside the backing store's lock.
    func importPrivateServerCapabilities(_ additions: [String: String], receipt: UUID) throws {
        var values = try readPrivateServerCapabilities()
        try ImportedCapabilities.merge(additions, receipt: receipt, into: &values)
        try savePrivateServerCapabilities(values)
    }
}

protocol SessionItemAccess {
    func read(_ account: String) -> (status: OSStatus, data: Data?)
    func write(_ data: Data, account: String) -> OSStatus
    func delete(_ account: String) -> OSStatus
}

extension KeychainItemAccess: SessionItemAccess {}

public protocol ProfileNoteVault: Sendable {
    func saveNote(_ note: String, for accountID: UUID) throws
    func readNote(for accountID: UUID) throws -> String?
    func loadNotes(for accountIDs: Set<UUID>, migrating legacy: [UUID: String]) throws -> [UUID: String]
    func deleteNote(for accountID: UUID) throws
}

public extension ProfileNoteVault {
    func loadNotes(for accountIDs: Set<UUID>, migrating legacy: [UUID: String]) throws -> [UUID: String] {
        var result: [UUID: String] = [:]
        for id in accountIDs {
            if let saved = try readNote(for: id) {
                result[id] = saved
            } else if let note = legacy[id], !note.isEmpty {
                try saveNote(note, for: id)
                result[id] = note
            }
        }
        return result
    }
}

public enum ProfileNoteVaultError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown Keychain error"
            return "macOS Keychain could not protect the profile note. \(detail) (\(status))"
        case .invalidData:
            return "The encrypted profile note could not be read from macOS Keychain."
        }
    }
}

public enum SecretVaultError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            switch status {
            case errSecAuthFailed:
                return "macOS blocked access to the saved Roblox sign-ins. Close every other copy of this app, open the installed app again, and retry."
            case errSecInteractionNotAllowed:
                return "macOS could not ask for Keychain access. Unlock your Mac, open the installed app, and retry."
            case errSecUserCanceled:
                return "Keychain access was canceled. Retry and approve the macOS request if it appears."
            default:
                let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown Keychain error"
                return "macOS Keychain could not save the Roblox sign-in. \(detail) (\(status))"
            }
        case .invalidData:
            return "The saved Roblox sign-in could not be read. Sign in to this account again."
        }
    }
}

// Each container is one Keychain item. Darwin open(2) serializes read-modify-write
// across app instances. No secrets are written to the per-user lock files.
private enum KeychainContainer: String {
    case sessions = "sessions-v2"
    case notes = "notes-v1"

    private var unavailable: Error {
        switch self {
        case .sessions: return SecretVaultError.unexpectedStatus(errSecNotAvailable)
        case .notes: return ProfileNoteVaultError.unexpectedStatus(errSecNotAvailable)
        }
    }

    func acquire() throws -> Int32 {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(".ramac-\(rawValue).lock")
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_EXLOCK, 0o600)
        guard fd >= 0 else { throw unavailable }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw unavailable
        }
        return fd
    }
}

public final class KeychainVault: SecretVault, @unchecked Sendable {
    private struct SessionContainer: Codable {
        var version = 2
        var sessions: [String: String]
    }

    private static let containerAccount = "sessions-v2"
    private static let legacyContainerAccount = "sessions-v1"
    private static let privateServerPrefix = "private-server:"
    private let access: any SessionItemAccess
    private var skipLegacyContainer = false

    public init(service: String = "io.github.rchase999.RobloxAccountManager.session") {
        access = KeychainItemAccess(service: service)
    }

    init(access: any SessionItemAccess) {
        self.access = access
    }

    public func save(_ secret: String, for accountID: UUID) throws {
        let fd = try KeychainContainer.sessions.acquire()
        defer { close(fd) }
        var sessions = try loadSessionsLocked()
        sessions[accountID.uuidString] = secret
        try saveSessionsLocked(sessions)
    }

    public func read(for accountID: UUID) throws -> String? {
        let fd = try KeychainContainer.sessions.acquire()
        defer { close(fd) }
        var sessions = try loadSessionsLocked()
        let account = accountID.uuidString
        if let secret = sessions[account] { return secret }

        let legacySecret: String?
        do {
            legacySecret = try readItemLocked(account: account)
        } catch where Self.isLegacyAccessFailure(error) {
            return nil
        }
        guard let legacySecret else { return nil }
        sessions[account] = legacySecret
        try saveSessionsLocked(sessions)
        try deleteItemLocked(account: account)
        return legacySecret
    }

    public func delete(for accountID: UUID) throws {
        let fd = try KeychainContainer.sessions.acquire()
        defer { close(fd) }
        var sessions = try loadSessionsLocked()
        sessions[accountID.uuidString] = nil
        if sessions.isEmpty {
            try deleteItemLocked(account: Self.containerAccount)
        } else {
            try saveSessionsLocked(sessions)
        }
        do {
            try deleteItemLocked(account: accountID.uuidString)
        } catch where Self.isLegacyAccessFailure(error) {
            // An older ad hoc build can own this obsolete item. The current
            // session is already removed from the active container.
        }
    }

    public func savePrivateServerCapabilities(_ capabilities: [String: String]) throws {
        let fd = try KeychainContainer.sessions.acquire()
        defer { close(fd) }
        let previous = try loadSessionsLocked()
        func isLink(_ key: String) -> Bool {
            key.hasPrefix(Self.privateServerPrefix) && key != ImportedCapabilities.receiptKey
        }
        var sessions = previous.filter { !isLink($0.key) }
        sessions.merge(capabilities.filter { isLink($0.key) }) { _, new in new }
        guard sessions != previous else { return }
        try saveSessionsLocked(sessions)
    }

    public func readPrivateServerCapabilities() throws -> [String: String] {
        let fd = try KeychainContainer.sessions.acquire()
        defer { close(fd) }
        return try loadSessionsLocked().filter { $0.key.hasPrefix(Self.privateServerPrefix) }
    }

    public func importPrivateServerCapabilities(_ additions: [String: String], receipt: UUID) throws {
        let fd = try KeychainContainer.sessions.acquire()
        defer { close(fd) }
        var sessions = try loadSessionsLocked()
        try ImportedCapabilities.merge(additions, receipt: receipt, into: &sessions)
        try saveSessionsLocked(sessions)
    }

    private func loadSessionsLocked() throws -> [String: String] {
        if let data = try readDataLocked(account: Self.containerAccount) {
            guard let container = try? JSONDecoder().decode(SessionContainer.self, from: data),
                  container.version == 2 else {
                throw SecretVaultError.invalidData
            }
            return container.sessions
        }

        guard !skipLegacyContainer else { return [:] }
        do {
            guard let legacyData = try readDataLocked(account: Self.legacyContainerAccount) else {
                return [:]
            }
            guard let legacy = try? JSONDecoder().decode(SessionContainer.self, from: legacyData),
                  legacy.version == 1 else {
                throw SecretVaultError.invalidData
            }
            try saveSessionsLocked(legacy.sessions)
            try? deleteItemLocked(account: Self.legacyContainerAccount)
            return legacy.sessions
        } catch where Self.isLegacyAccessFailure(error) {
            // Ad hoc signatures change after a rebuild. macOS can reject the
            // old item before it can show an approval prompt. Start a fresh,
            // versioned container so adding an account still works. Existing
            // account metadata remains and can be signed in again once.
            skipLegacyContainer = true
            return [:]
        }
    }

    private func saveSessionsLocked(_ sessions: [String: String]) throws {
        let data = try JSONEncoder().encode(SessionContainer(sessions: sessions))
        let status = access.write(data, account: Self.containerAccount)
        guard status == errSecSuccess else {
            throw SecretVaultError.unexpectedStatus(status)
        }
    }

    private func readItemLocked(account: String) throws -> String? {
        guard let data = try readDataLocked(account: account) else { return nil }
        guard let secret = String(data: data, encoding: .utf8) else {
            throw SecretVaultError.invalidData
        }
        return secret
    }

    private func readDataLocked(account: String) throws -> Data? {
        let (status, data) = access.read(account)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw SecretVaultError.unexpectedStatus(status)
        }
        guard let data else { throw SecretVaultError.invalidData }
        return data
    }

    private func deleteItemLocked(account: String) throws {
        let status = access.delete(account)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecretVaultError.unexpectedStatus(status)
        }
    }

    private static func isLegacyAccessFailure(_ error: Error) -> Bool {
        guard let vaultError = error as? SecretVaultError else { return false }
        guard case .unexpectedStatus(let status) = vaultError else { return false }
        return status == errSecAuthFailed
            || status == errSecInteractionNotAllowed
            || status == errSecUserCanceled
    }
}

public final class KeychainProfileNoteVault: ProfileNoteVault, @unchecked Sendable {
    private struct NoteContainer: Codable {
        let version: Int
        var notes: [String: String]

        init(notes: [String: String]) {
            version = 1
            self.notes = notes
        }
    }

    private static let containerAccount = "notes-v1"
    private let access: any SessionItemAccess

    public init(service: String = "io.github.rchase999.RobloxAccountManager.profile-notes") {
        access = KeychainItemAccess(service: service)
    }

    init(access: any SessionItemAccess) {
        self.access = access
    }

    public func saveNote(_ note: String, for accountID: UUID) throws {
        let fd = try KeychainContainer.notes.acquire()
        defer { close(fd) }
        var notes = try loadNotesLocked()
        notes[accountID.uuidString] = note
        try saveNotesLocked(notes)
    }

    public func readNote(for accountID: UUID) throws -> String? {
        let fd = try KeychainContainer.notes.acquire()
        defer { close(fd) }
        return try loadNotesLocked()[accountID.uuidString]
    }

    // A load holds one snapshot only for this call. Merge missing legacy notes under
    // the same lock so another app's newer note always takes precedence.
    public func loadNotes(for accountIDs: Set<UUID>, migrating legacy: [UUID: String]) throws -> [UUID: String] {
        guard !accountIDs.isEmpty else { return [:] }
        let fd = try KeychainContainer.notes.acquire()
        defer { close(fd) }
        var notes = try loadNotesLocked()
        var result: [UUID: String] = [:]
        var changed = false
        for id in accountIDs {
            if let saved = notes[id.uuidString] {
                result[id] = saved
            } else if let note = legacy[id], !note.isEmpty {
                notes[id.uuidString] = note
                result[id] = note
                changed = true
            }
        }
        if changed { try saveNotesLocked(notes) }
        return result
    }

    public func deleteNote(for accountID: UUID) throws {
        let fd = try KeychainContainer.notes.acquire()
        defer { close(fd) }
        var notes = try loadNotesLocked()
        notes[accountID.uuidString] = nil
        if notes.isEmpty {
            let status = access.delete(Self.containerAccount)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw ProfileNoteVaultError.unexpectedStatus(status)
            }
        } else {
            try saveNotesLocked(notes)
        }
    }

    private func loadNotesLocked() throws -> [String: String] {
        let (status, data) = access.read(Self.containerAccount)
        if status == errSecItemNotFound {
            return [:]
        }
        guard status == errSecSuccess else {
            throw ProfileNoteVaultError.unexpectedStatus(status)
        }
        guard let data,
              let container = try? JSONDecoder().decode(NoteContainer.self, from: data),
              container.version == 1 else {
            throw ProfileNoteVaultError.invalidData
        }
        return container.notes
    }

    private func saveNotesLocked(_ notes: [String: String]) throws {
        let data = try JSONEncoder().encode(NoteContainer(notes: notes))
        let status = access.write(data, account: Self.containerAccount)
        guard status == errSecSuccess else {
            throw ProfileNoteVaultError.unexpectedStatus(status)
        }
    }
}
