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
        let vault = MemoryVault()
        let accounts = (1...24).map { index in
            ManagedAccount(
                userID: Int64(index), username: "orchard_account_\(index)",
                displayName: "Orchard \(index)", alias: "Long profile name for weekend sessions \(index)",
                group: "Orchard friends with a very long group name", savedPlaceID: "700"
            )
        }
        try repository.save(accounts)
        for account in accounts.dropLast() {
            try vault.save("cookie-\(account.userID)", for: account.id)
        }
        return AccountStore(
            repository: repository, vault: vault, api: BatchMockAPI(),
            launcher: BatchMockLauncher(failingAccountID: nil), experienceMetadataProvider: FixtureGame(),
            windowLayout: WindowLayoutController(repository: AppSmokeTestStorage()), settingsDefaults: defaults
        )
    }

    func testSavedSetReviewPreservesFooterForLongList() async throws {
        let store = try makeStore()
        let first = try XCTUnwrap(store.accounts.first)
        let set = LaunchSet(
            name: "Weekend sessions for all Orchard and Harbor friends",
            accountIDs: store.accounts.map(\.id), placeID: 700, experienceName: "Orchard",
            accountGames: [first.id: LaunchSetGame(placeID: 800, name: "Harbor", needsServerSelection: true)]
        )
        XCTAssertTrue(store.saveLaunchSet(set))
        try await resize(LaunchSetsView(store: store), name: "sets", sizes: [(760, 480), (1024, 700), (760, 480)])
        let editor = LaunchSetEditor(store: store, draft: .constant(set), onRun: { _ in
            XCTFail("Resizing must not review a launch")
        }, onSave: { XCTFail("Resizing must not save a draft") })
        try await resize(editor, name: "editor", sizes: [(420, 480), (500, 480), (740, 700), (420, 480)])
        let id = UUID()
        await store.runLaunchSet(set, requestID: id)
        let review = try XCTUnwrap(store.launchReview)
        XCTAssertEqual(review.rows.count, 24)
        XCTAssertEqual(review.readyIDs.count, 22)
        let sheet = LaunchReviewView(store: store, requestID: id)
            .adaptiveSheet(width: 690, height: 560)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        try await resize(sheet, name: "review", sizes: [(540, 280), (760, 480), (900, 600), (1024, 700), (540, 280)],
                         preferredSheet: CGSize(width: 690, height: 560))
        XCTAssertNil(store.launchReview, "Escape must cancel the review")
    }

    func testLastSessionWithPublicServersPreservesFallbackAndFooter() async throws {
        let store = try makeStore()
        let records = store.accounts.map {
            SessionLaunch(accountID: $0.id, placeID: 700, publicJobID: UUID().uuidString,
                          usesPrivateServer: false, settings: .unchanged)
        }
        var selection: SessionSelection?
        let sheet = LastSessionView(store: store, records: records) {
            XCTAssertNil(selection)
            selection = $0
        }
        .adaptiveSheet(width: 580, height: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        try await resize(sheet, name: "last-session", sizes: [(540, 280), (760, 480), (900, 600), (540, 280)],
                         preferredSheet: CGSize(width: 580, height: 440))
        let submitted = try XCTUnwrap(selection, "Return must request a review")
        XCTAssertEqual(submitted.accountIDs, Set(records.map(\.accountID)))
        XCTAssertFalse(submitted.useAnotherPublicServer, "Fallback requires explicit approval")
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

    private func firstView<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews {
            if let match = firstView(type, in: child) { return match }
        }
        return nil
    }

    private func resize<Content: View>(
        _ content: Content, name: String, sizes: [(Int, Int)], preferredSheet: CGSize? = nil
    ) async throws {
        // NSHostingController.sizeThatFits(in:) measures SwiftUI's response to the
        // proposal independently of AppKit's content view autoresizing mask.
        let host = NSHostingController(rootView: content.trackWindowSize())
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        host.view.wantsLayer = true
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for (width, height) in sizes {
            let size = CGSize(width: width, height: height)
            window.setContentSize(size)
            host.view.layoutSubtreeIfNeeded()
            // Let view preferences and the compact layout pass propagate on the main actor.
            try await Task.sleep(nanoseconds: 80_000_000)
            host.view.layoutSubtreeIfNeeded()
            host.view.displayIfNeeded()
            CATransaction.flush()
            let fit = host.sizeThatFits(in: size)
            let label = "\(name)-\(width)x\(height)"
            if name == "accounts" || name == "batch" {
                // A fixed-height footer can force the split view beyond both
                // edges even when the host reports that it fits the window.
                let split = try XCTUnwrap(firstView(NSSplitView.self, in: host.view), label)
                let frame = split.convert(split.bounds, to: host.view)
                XCTAssertEqual(frame.minY, 0, accuracy: 1, label)
                XCTAssertEqual(frame.maxY, size.height, accuracy: 1, label)
                XCTAssertEqual(frame.minX, 0, accuracy: 1, label)
                XCTAssertEqual(frame.maxX, size.width, accuracy: 1, label)
            }
            if let preferredSheet {
                // The long list must scroll within the sheet, with space reserved
                // outside its viewport for the persistent confirmation controls.
                let scroll = try XCTUnwrap(firstView(NSScrollView.self, in: host.view), label)
                let document = try XCTUnwrap(scroll.documentView, label)
                let viewport = scroll.convert(scroll.bounds, to: host.view)
                let sheet = AppGeometry.sheetSize(preferred: preferredSheet, parent: size)
                let edge = (size.height - sheet.height) / 2
                if name == "last-session" {
                    // Both the title and public server fallback must fit above the list.
                    XCTAssertGreaterThanOrEqual(viewport.minY - edge, 50, label)
                }
                XCTAssertGreaterThan(document.bounds.height, viewport.height, label)
                XCTAssertGreaterThan(viewport.height, 100, label)
                XCTAssertLessThanOrEqual(document.bounds.width, scroll.contentSize.width + 1, label)
                XCTAssertLessThanOrEqual(viewport.maxY + 36, size.height - edge, label)
            }
            XCTAssertEqual(host.view.bounds.width, size.width, accuracy: 1, label)
            XCTAssertEqual(host.view.bounds.height, size.height, accuracy: 1, label)
            XCTAssertGreaterThan(fit.width, 0, label)
            XCTAssertGreaterThan(fit.height, 0, label)
            XCTAssertLessThanOrEqual(fit.width, size.width + 1, label)
            XCTAssertLessThanOrEqual(fit.height, size.height + 1, label)
            if let path = ProcessInfo.processInfo.environment["RAM_WINDOW_LAYOUT_SNAPSHOTS"] {
                let image = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: image)).cgContext
                context.setFillColor(NSColor.windowBackgroundColor.cgColor)
                context.fill(host.view.bounds)
                let layer = try XCTUnwrap(host.view.layer)
                if host.view.isFlipped {
                    context.translateBy(x: 0, y: size.height)
                    context.scaleBy(x: 1, y: -1)
                }
                layer.render(in: context)
                let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
                try data.write(to: URL(fileURLWithPath: path).appendingPathComponent("\(label).png"), options: .atomic)
            }
        }
        if name == "review" || name == "last-session" {
            // Send only to this synthetic window. Return requests a review in
            // Last Session, and Escape cancels the separate launch review.
            let key = name == "review" ? "\u{1B}" : "\r"
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: name == "review" ? 53 : 36
            ))
            XCTAssertTrue(window.performKeyEquivalent(with: event), name)
        }
    }
}
