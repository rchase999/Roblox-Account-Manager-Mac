import Foundation
import RAMacCore

extension LaunchSet {
    mutating func chooseSharedServer(_ choice: ServerStrategy) {
        serverStrategy = choice
        needsServerSelection = false
    }

    var needsSharedServerChoice: Bool {
        if needsServerSelection { return true }
        guard case .privateServerLink(let value) = serverStrategy else { return false }
        return RobloxServerSelection.savedValue(value).persistedValue.isEmpty
    }
}

extension LaunchSetGame {
    // Version 1.5 sometimes stored the private server label as the game
    // name. That label can include a bare access code, even after deletion.
    var displayGameName: String? {
        guard privateServerID == nil, !needsServerSelection else { return nil }
        return name.flatMap(LaunchReview.safeName)
    }

    func needsServerChoice(in servers: [SavedPrivateServer]) -> Bool {
        if needsServerSelection { return true }
        guard let id = privateServerID else { return false }
        return !servers.contains {
            $0.id == id && $0.placeID == placeID && !RobloxServerSelection.savedValue($0.link).persistedValue.isEmpty
        }
    }

    // Changing a game or its display name is not consent to use public matchmaking.
    mutating func selectGame(placeID: Int64, name: String?) {
        if self.placeID != placeID, privateServerID != nil {
            privateServerID = nil
            needsServerSelection = true
        }
        self.placeID = placeID
        self.name = name
    }

    mutating func choosePublicServer() {
        if privateServerID != nil || needsServerSelection { name = nil }
        privateServerID = nil
        needsServerSelection = false
    }
}
