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
        privateServerID = nil
        needsServerSelection = false
    }
}
