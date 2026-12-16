import AppKit
import SwiftUI
import XCTest
@testable import RAMacApp
@testable import RAMacCore

/// Opt in on a logged-in desktop with RAM_RUN_WINDOWED_LAYOUT_TESTS=1.
/// RAM_WINDOW_LAYOUT_SNAPSHOTS can point to an empty test output directory.
/// Only the hosted synthetic view is rendered, never the desktop or other windows.
@MainActor
final class WindowedLayoutTests: XCTestCase {
    private struct FixtureGame: ExperienceMetadataProviding {
        func metadata(placeID: Int64) async throws -> ExperienceMetadata {
            ExperienceMetadata(placeID: placeID, universeID: 7, name: "Orchard Adventure with Friends", thumbnailURLString: nil)
        }
    }

    private func makeStore() throws -> AccountStore {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RAM_RUN_WINDOWED_LAYOUT_TESTS"] == "1",
                          "Set RAM_RUN_WINDOWED_LAYOUT_TESTS=1 in a desktop session.")
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "windowed-layout-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        let repository = AccountRepository(dataDirectory: directory)
        try repository.save((1...24).map { index in
            ManagedAccount(
                userID: Int64(index), username: "orchard_account_\(index)",
                displayName: "Orchard \(index)", alias: "Long profile name for weekend sessions \(index)",
                group: "Orchard friends with a very long group name", savedPlaceID: "700"
            )
        })
        return AccountStore(
            repository: repository, vault: MemoryVault(), api: BatchMockAPI(),
            launcher: BatchMockLauncher(failingAccountID: nil), experienceMetadataProvider: FixtureGame(),
            windowLayout: WindowLayoutController(repository: AppSmokeTestStorage()), settingsDefaults: defaults
        )
    }

    func testAccountsAndBatchResizeBackToCompactWindow() async throws {
        let store = try makeStore()
        let sizes = [(900, 600), (1024, 700), (1120, 720), (800, 520), (900, 600)]
        let main = ContentView(store: store, updater: SoftwareUpdateController(), performsAutomaticChecks: false)
            .frame(minWidth: 800, minHeight: 520)
        try await resize(main, name: "accounts", sizes: sizes)
        for account in store.accounts { store.toggleBatchSelection(account) }
        XCTAssertEqual(store.batchSelectedIDs.count, 24)
        try await resize(main, name: "batch", sizes: sizes)
    }

    func testWideSidebarLeavesUsableDetailAndBatchPanels() async throws {
        let store = try makeStore()
        let sizes = [(520, 600), (740, 700), (420, 520), (520, 600)]
        let account = try XCTUnwrap(store.selectedAccount)
        try await resize(AccountDetailView(store: store, account: account), name: "detail", sizes: sizes)
        for account in store.accounts { store.toggleBatchSelection(account) }
        let batch = BatchLaunchBar(
            store: store, placeID: .constant(""), serverSelection: .constant(.automatic),
            onRequestModifiedFallback: {}
        )
        try await resize(batch, name: "batch-detail", sizes: sizes)
    }

    private func resize<Content: View>(_ content: Content, name: String, sizes: [(Int, Int)]) async throws {
        // NSHostingController.sizeThatFits(in:) measures SwiftUI's response to the
        // proposal independently of AppKit's content view autoresizing mask.
        let host = NSHostingController(rootView: content.trackWindowSize())
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for (width, height) in sizes {
            let size = CGSize(width: width, height: height)
            window.setContentSize(size)
            host.view.layoutSubtreeIfNeeded()
            // Let view preferences and the compact layout pass propagate on the main actor.
            try await Task.sleep(nanoseconds: 80_000_000)
            host.view.layoutSubtreeIfNeeded()
            let fit = host.sizeThatFits(in: size)
            let label = "\(name)-\(width)x\(height)"
            XCTAssertEqual(host.view.bounds.width, size.width, accuracy: 1, label)
            XCTAssertEqual(host.view.bounds.height, size.height, accuracy: 1, label)
            XCTAssertGreaterThan(fit.width, 0, label)
            XCTAssertGreaterThan(fit.height, 0, label)
            XCTAssertLessThanOrEqual(fit.width, size.width + 1, label)
            XCTAssertLessThanOrEqual(fit.height, size.height + 1, label)
            if let path = ProcessInfo.processInfo.environment["RAM_WINDOW_LAYOUT_SNAPSHOTS"] {
                let image = try XCTUnwrap(host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds))
                host.view.cacheDisplay(in: host.view.bounds, to: image)
                let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
                try data.write(to: URL(fileURLWithPath: path).appendingPathComponent("\(label).png"), options: .atomic)
            }
        }
    }
}
