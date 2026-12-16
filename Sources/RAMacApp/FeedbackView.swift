import AppKit
import SwiftUI
import RAMacCore

struct FeedbackMetadata: Equatable {
    let appVersion: String
    let build: String
    let macOSVersion: String
    let processor: String

    static var current: FeedbackMetadata {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "Unknown"
        let build = info["CFBundleVersion"] as? String ?? "Unknown"
        let system = ProcessInfo.processInfo.operatingSystemVersion

        #if arch(arm64)
        let processor = "Apple silicon"
        #elseif arch(x86_64)
        let processor = "Intel"
        #else
        let processor = "Unknown"
        #endif

        return FeedbackMetadata(
            appVersion: version,
            build: build,
            macOSVersion: "macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
            processor: processor
        )
    }

    var versionDescription: String {
        "Version \(appVersion) (\(build))"
    }

    var systemDescription: String {
        "\(macOSVersion), \(processor)"
    }

    func issueURL(includesAppVersion: Bool, includesSystemInformation: Bool) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "github.com"
        components.path = "/\(GitHubSoftwareUpdateService.repository)/issues/new"
        var details: [String] = []
        if includesAppVersion { details.append(versionDescription) }
        if includesSystemInformation { details.append(systemDescription) }
        if !details.isEmpty {
            components.queryItems = [URLQueryItem(name: "body", value: details.joined(separator: "\n") + "\n\n")]
        }
        return components.url
    }
}

struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var includesAppVersion = true
    @State private var includesSystemInformation = false
    private let metadata = FeedbackMetadata.current

    var body: some View {
        NavigationStack {
            Form {
                Section("Community feedback") {
                    Text("Open a draft issue on GitHub to report a bug or suggest a feature. Issues are public once you submit them.")
                    Text("Keep account details, session values and private server links out of your report.")
                        .foregroundStyle(.secondary)
                }
                Section("Include in the draft") {
                    Toggle(metadata.versionDescription, isOn: $includesAppVersion)
                    Toggle(metadata.systemDescription, isOn: $includesSystemInformation)
                }
                if let url = metadata.issueURL(
                    includesAppVersion: includesAppVersion,
                    includesSystemInformation: includesSystemInformation
                ) {
                    Link("Open GitHub Issue Form", destination: url)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Send Feedback")
            .toolbar {
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .frame(minWidth: 480, minHeight: 360)
    }
}
