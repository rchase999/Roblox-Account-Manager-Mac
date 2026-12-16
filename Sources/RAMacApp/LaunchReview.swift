import Foundation
import RAMacCore

/// Presentation data only. The request can outlive many checks, but approval
/// always belongs to one specific result of those checks.
struct LaunchReview: Identifiable, Equatable {
    enum Status: Equatable {
        case ready
        case running
        case blocked(String)
    }

    struct Row: Identifiable, Equatable {
        let id: UUID
        let username: String
        let gameName: String?
        let placeID: Int64?
        let serverLabel: String
        let settings: RobloxLaunchSettings
        let placementLabel: String
        let status: Status
        let canChooseServer: Bool
    }

    let id = UUID()
    let requestID: UUID
    let title: String
    let rows: [Row]
    let playerIssue: String?
    var notice: String?

    var readyIDs: Set<UUID> {
        Set(rows.lazy.filter { $0.status == .ready }.map(\.id))
    }

    // User-editable labels can include a pasted link or a Keychain reference.
    static func safeName(_ value: String) -> String? {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = (clean.removingPercentEncoding ?? clean).lowercased()
        guard !clean.isEmpty, ![
            "roblosecurity", "authentication-ticket", "privateserverlinkcode", "keychain:",
            "://", "roblox.com/", "share?code", "accesscode="
        ].contains(where: lower.contains) else { return nil }
        let line = clean.components(separatedBy: .newlines).joined(separator: " ")
        return line.count > 120 ? String(line.prefix(120)) + "…" : line
    }

    static func safeServerName(_ server: SavedPrivateServer) -> String? {
        if let code = RobloxLaunchURLBuilder.privateLinkCode(from: server.link)
            ?? RobloxLaunchURLBuilder.privateShareCode(from: server.link),
           server.name.localizedCaseInsensitiveContains(code) { return nil }
        return safeName(server.name)
    }
}
