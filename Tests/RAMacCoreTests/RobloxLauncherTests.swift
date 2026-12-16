import AppKit
import Darwin
import Foundation
import Security
import XCTest
@testable import RAMacCore

final class RobloxLauncherTests: XCTestCase {
    private let builder = RobloxLaunchURLBuilder()

    func testOfficialSignatureRequirementUsesCodesignInlineArgument() {
        let appURL = URL(fileURLWithPath: "/Applications/Roblox.app", isDirectory: true)
        let arguments = ParallelRobloxLauncher.officialVerificationArguments(for: appURL)

        XCTAssertTrue(arguments.contains("-R=\(ParallelRobloxLauncher.officialCodeRequirement)"))
        XCTAssertFalse(arguments.contains("-R"))
        XCTAssertEqual(arguments.last, appURL.path)
    }

    func testOfficialSignatureRequirementRejectsOtherSignedExecutables() throws {
        let codesignURL = URL(fileURLWithPath: "/usr/bin/codesign")
        let executableURL = URL(fileURLWithPath: "/usr/bin/true")
        _ = try ParallelRobloxLauncher.collectCommandOutput(
            executable: codesignURL,
            arguments: ["--verify", "--strict", executableURL.path]
        )

        XCTAssertThrowsError(try ParallelRobloxLauncher.collectCommandOutput(
            executable: codesignURL,
            arguments: ParallelRobloxLauncher.officialVerificationArguments(for: executableURL)
        ))
    }

    func testCommandOutputLargerThanAPipeBufferDoesNotDeadlock() throws {
        let output = try ParallelRobloxLauncher.collectCommandOutput(
            executable: URL(fileURLWithPath: "/usr/bin/jot"),
            arguments: ["50000"]
        )

        XCTAssertTrue(output.hasPrefix("1\n2\n3\n"))
        XCTAssertTrue(output.hasSuffix("50000\n"))
        XCTAssertGreaterThan(output.utf8.count, 64 * 1024)
    }

    func testPublicLaunchURLUsesMacProtocolAndEncodedRequest() throws {
        let url = try builder.makeURL(
            ticket: "ticket-value",
            placeID: 920587237,
            trackerID: "123456789012",
            launchTime: 1_700_000_000_000
        )
        XCTAssertEqual(url.scheme, "roblox-player")
        XCTAssertTrue(url.absoluteString.contains("gameinfo:ticket-value"))
        XCTAssertTrue(url.absoluteString.contains("placeId%3D920587237"))
        XCTAssertTrue(url.absoluteString.contains("%26isPlayTogetherGame%3Dfalse"))
    }

    func testAppLaunchURLSelectsAccountWithoutJoiningAGame() throws {
        let url = try builder.makeAppURL(ticket: "account-ticket")

        XCTAssertEqual(url.scheme, "roblox-player")
        XCTAssertTrue(url.absoluteString.contains("launchmode:app"))
        XCTAssertTrue(url.absoluteString.contains("gameinfo:account-ticket"))
        XCTAssertFalse(url.absoluteString.contains("placelauncherurl"))
    }

    func testJobAndPrivateServerRequests() throws {
        let job = try builder.makeURL(
            ticket: "ticket",
            placeID: 10,
            target: .job("job-id"),
            trackerID: "123456789012",
            launchTime: 1
        )
        XCTAssertTrue(job.absoluteString.contains("RequestGameJob"))
        XCTAssertTrue(job.absoluteString.contains("gameId%3Djob-id"))

        let privateServer = try builder.makeURL(
            ticket: "ticket",
            placeID: 10,
            target: .privateServer(accessCode: "access", linkCode: "link"),
            trackerID: "123456789012",
            launchTime: 1
        )
        XCTAssertTrue(privateServer.absoluteString.contains("RequestPrivateGame"))
        XCTAssertTrue(privateServer.absoluteString.contains("accessCode%3Daccess"))
        XCTAssertTrue(privateServer.absoluteString.contains("linkCode%3Dlink"))
    }

    func testFollowUserRequestUsesTheFriendUserID() throws {
        let follow = try builder.makeURL(
            ticket: "ticket",
            placeID: 1818,
            target: .followUser(42),
            trackerID: "123456789012",
            launchTime: 1
        )

        XCTAssertTrue(follow.absoluteString.contains("RequestFollowUser"))
        XCTAssertTrue(follow.absoluteString.contains("userId%3D42"))
        XCTAssertFalse(follow.absoluteString.contains("RequestGameJob"))
    }

    func testWebsitePlayLinkParsesAutomaticAndSpecificServerTargets() throws {
        let automaticURL = try builder.makeURL(
            ticket: "page-ticket-that-must-not-be-reused",
            placeID: 1818,
            trackerID: "123456789012",
            launchTime: 1
        )
        let jobURL = try builder.makeURL(
            ticket: "another-page-ticket",
            placeID: 1818,
            target: .job("11111111-2222-3333-4444-555555555555"),
            trackerID: "123456789012",
            launchTime: 1
        )

        XCTAssertEqual(
            RobloxWebLaunchRequestParser.parse(automaticURL),
            RobloxWebLaunchRequest(placeID: 1818, server: .automatic)
        )
        XCTAssertEqual(
            RobloxWebLaunchRequestParser.parse(jobURL),
            RobloxWebLaunchRequest(
                placeID: 1818,
                server: .manualJob("11111111-2222-3333-4444-555555555555")
            )
        )
    }

    func testWebsitePrivatePlayLinkKeepsOnlyTheReusableLinkCode() throws {
        let pageURL = try builder.makeURL(
            ticket: "page-ticket",
            placeID: 1818,
            target: .privateServer(accessCode: "page-access-code", linkCode: "private-link-code"),
            trackerID: "123456789012",
            launchTime: 1
        )
        let request = try XCTUnwrap(RobloxWebLaunchRequestParser.parse(pageURL))

        XCTAssertEqual(request.placeID, 1818)
        guard case .privateLink(let link) = request.server else {
            return XCTFail("Expected a private link target")
        }
        XCTAssertEqual(RobloxLaunchURLBuilder.privateLinkCode(from: link), "private-link-code")
        XCTAssertFalse(link.contains("page-access-code"))
        XCTAssertFalse(link.contains("page-ticket"))
    }

    func testWebsitePlayParserAcceptsOfficialDirectLinkAndRejectsAnotherLauncherHost() throws {
        let direct = try XCTUnwrap(URL(string: "roblox://placeId=1818&launchData=ignored"))
        XCTAssertEqual(
            RobloxWebLaunchRequestParser.parse(direct),
            RobloxWebLaunchRequest(placeID: 1818, server: .automatic)
        )

        let unsafeLauncher = "https://example.com/game/PlaceLauncher.ashx?request=RequestGame&placeId=1818"
        let encoded = try XCTUnwrap(
            unsafeLauncher.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        )
        let unsafeURL = try XCTUnwrap(URL(string: "roblox-player:1+launchmode:play+placelauncherurl:\(encoded)"))
        XCTAssertNil(RobloxWebLaunchRequestParser.parse(unsafeURL))
    }

    func testWebsiteCurrentShareLinkBecomesAnAccountResolvedPrivateLaunch() throws {
        let url = try XCTUnwrap(
            URL(string: "roblox://navigation/share_links?code=current-share-code&type=Server")
        )
        let request = try XCTUnwrap(RobloxWebLaunchRequestParser.parse(url))

        XCTAssertEqual(request.placeID, 0)
        guard case .privateLink(let link) = request.server else {
            return XCTFail("Expected a private share link")
        }
        XCTAssertEqual(RobloxLaunchURLBuilder.privateShareCode(from: link), "current-share-code")
    }

    func testWebsiteDirectPrivateLaunchKeepsLinkCodeAndDropsAccessCode() throws {
        let url = try XCTUnwrap(URL(
            string: "roblox://experiences/start?placeId=1818&accessCode=page-access&linkCode=private-link"
        ))
        let request = try XCTUnwrap(RobloxWebLaunchRequestParser.parse(url))

        XCTAssertEqual(request.placeID, 1818)
        guard case .privateLink(let link) = request.server else {
            return XCTFail("Expected a private link target")
        }
        XCTAssertEqual(RobloxLaunchURLBuilder.privateLinkCode(from: link), "private-link")
        XCTAssertFalse(link.contains("page-access"))
    }

    func testWebsiteReservedServerWithoutReusableLinkCodeIsRejected() throws {
        let url = try XCTUnwrap(URL(
            string: "roblox://experiences/start?placeId=1818&reservedServerAccessCode=one-use-secret"
        ))

        XCTAssertNil(RobloxWebLaunchRequestParser.parse(url))
    }

    func testWebsitePlayParserAcceptsCurrentRobloxWebsiteLauncherHost() throws {
        let launcher = "https://www.roblox.com/Game/PlaceLauncher.ashx?request=RequestGame&placeId=1818&isPlayTogetherGame=false"
        let encoded = try XCTUnwrap(
            launcher.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        )
        let url = try XCTUnwrap(
            URL(string: "roblox-player:1+launchmode:play+gameinfo:page-ticket+placelauncherurl:\(encoded)")
        )

        XCTAssertEqual(
            RobloxWebLaunchRequestParser.parse(url),
            RobloxWebLaunchRequest(placeID: 1818, server: .automatic)
        )
    }

    func testPrivateLinkParsing() {
        XCTAssertEqual(
            RobloxLaunchURLBuilder.privateLinkCode(
                from: "https://www.roblox.com/games/10/Name?privateServerLinkCode=abc-123"
            ),
            "abc-123"
        )
        XCTAssertNil(RobloxLaunchURLBuilder.privateLinkCode(from: "not a link"))
    }

    func testServerSelectionDoesNotPersistDiscoveredJobIDs() {
        let jobID = "11111111-2222-3333-4444-555555555555"
        XCTAssertEqual(
            RobloxServerSelection.publicInstance(jobID: jobID, playing: 2, maxPlayers: 8).persistedValue,
            ""
        )
        XCTAssertEqual(
            RobloxServerSelection.player(username: "builder", userID: 42, jobID: jobID).persistedValue,
            ""
        )
        XCTAssertEqual(RobloxServerSelection.manualJob(jobID).persistedValue, "")
    }

    func testModernPrivateShareLinkIsRecognizedSeparately() {
        let link = "https://www.roblox.com/share?code=abc123&type=Server"
        XCTAssertEqual(RobloxLaunchURLBuilder.privateShareCode(from: link), "abc123")
        XCTAssertNil(RobloxLaunchURLBuilder.privateLinkCode(from: link))
        XCTAssertEqual(RobloxServerSelection.savedValue(link), .privateLink(link))
        XCTAssertEqual(
            RobloxLaunchURLBuilder.privateShareCode(
                from: "https://www.roblox.com/share-links?type=Server&code=abc123"
            ),
            "abc123"
        )
    }

    func testPrivateServerLinksRejectLookAlikeDomains() {
        XCTAssertNil(RobloxLaunchURLBuilder.privateShareCode(
            from: "https://evilroblox.com/share?code=abc123&type=Server"
        ))
        XCTAssertNil(RobloxLaunchURLBuilder.privateLinkCode(
            from: "https://evilroblox.com/games/123?privateServerLinkCode=abc123"
        ))
    }

    func testRejectsInvalidPlace() {
        XCTAssertThrowsError(try builder.makeURL(ticket: "ticket", placeID: 0))
    }

    func testParallelBundleIdentifierIsSharedForPermissionReuse() {
        let first = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let second = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        XCTAssertEqual(
            ParallelRobloxLauncher.bundleIdentifier(for: first),
            ParallelRobloxLauncher.parallelBundleIdentifier
        )
        XCTAssertEqual(
            ParallelRobloxLauncher.bundleIdentifier(for: first),
            ParallelRobloxLauncher.bundleIdentifier(for: second)
        )
    }

    func testEachManagedAccountGetsASeparateRobloxHome() {
        let root = URL(fileURLWithPath: "/tmp/ram-instance-root", isDirectory: true)
        let first = UUID()
        let second = UUID()

        let firstHome = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: root, accountID: first)
        let secondHome = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: root, accountID: second)

        XCTAssertNotEqual(firstHome, secondHome)
        XCTAssertTrue(firstHome.path.hasSuffix("/\(first.uuidString)/Home"))
        XCTAssertTrue(secondHome.path.hasSuffix("/\(second.uuidString)/Home"))
    }

    func testLaunchSettingsDoNotCreateAFileWithoutOverrides() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-launch-settings-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let accountID = UUID()
        let instancesRoot = root.appendingPathComponent("Instances", isDirectory: true)
        let settingsDirectory = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: instancesRoot, accountID: accountID)
            .appendingPathComponent("Library/Roblox")
        let launcher = ParallelRobloxLauncher(instancesRoot: instancesRoot)
        _ = try await launcher.prepareIsolatedEnvironment(for: accountID)

        try await launcher.prepareLaunchSettings(.unchanged, for: accountID)

        let settingsURL = settingsDirectory.appendingPathComponent("GlobalBasicSettings_13.xml")
        XCTAssertFalse(FileManager.default.fileExists(atPath: settingsURL.path))
    }

    func testLaunchSettingsCreateFirstFileAndPreserveUnselectedValues() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-launch-settings-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let accountID = UUID()
        let instancesRoot = root.appendingPathComponent("Instances", isDirectory: true)
        let settingsDirectory = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: instancesRoot, accountID: accountID)
            .appendingPathComponent("Library/Roblox")
        let launcher = ParallelRobloxLauncher(instancesRoot: instancesRoot)
        _ = try await launcher.prepareIsolatedEnvironment(for: accountID)
        let settingsURL = settingsDirectory.appendingPathComponent("GlobalBasicSettings_13.xml")
        try FileManager.default.createDirectory(at: settingsDirectory, withIntermediateDirectories: true)
        try """
        <roblox version="4">
          <Item class="UserGameSettings">
            <Properties>
              <int name="GraphicsQualityLevel">21</int>
              <token name="SavedQualityLevel">10</token>
              <float name="MasterVolume">1</float>
              <string name="UnrelatedSetting">keep-me</string>
            </Properties>
          </Item>
        </roblox>
        """.write(to: settingsURL, atomically: true, encoding: .utf8)

        try await launcher.prepareLaunchSettings(
            RobloxLaunchSettings(graphics: .manual, graphicsQuality: 3),
            for: accountID
        )
        var document = try XMLDocument(data: Data(contentsOf: settingsURL))
        XCTAssertEqual(try settingValue("SavedQualityLevel", in: document), "3")
        XCTAssertEqual(try settingValue("MasterVolume", in: document), "1")
        XCTAssertEqual(try settingValue("GraphicsQualityLevel", in: document), "21")
        XCTAssertEqual(try settingValue("UnrelatedSetting", in: document), "keep-me")

        try await launcher.prepareLaunchSettings(
            RobloxLaunchSettings(graphics: .unchanged, overridesVolume: true, volume: 0.25),
            for: accountID
        )
        document = try XMLDocument(data: Data(contentsOf: settingsURL))
        XCTAssertEqual(try settingValue("SavedQualityLevel", in: document), "3")
        XCTAssertEqual(try settingValue("MasterVolume", in: document), "0.25")
        XCTAssertEqual(try settingValue("GraphicsQualityLevel", in: document), "21")
        XCTAssertEqual(try settingValue("UnrelatedSetting", in: document), "keep-me")
        let secondID = UUID()
        try await launcher.prepareLaunchSettings(
            RobloxLaunchSettings(graphics: .manual, graphicsQuality: 8, overridesVolume: true, volume: 0.75),
            for: secondID
        )
        let secondURL = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: instancesRoot, accountID: secondID)
            .appendingPathComponent("Library/Roblox/GlobalBasicSettings_13.xml")
        let second = try XMLDocument(data: Data(contentsOf: secondURL))
        XCTAssertEqual(try settingValue("SavedQualityLevel", in: second), "8")
        XCTAssertEqual(try settingValue("MasterVolume", in: second), "0.75")
        let firstAfterSecondLaunch = try XMLDocument(data: Data(contentsOf: settingsURL))
        XCTAssertEqual(try settingValue("MasterVolume", in: firstAfterSecondLaunch), "0.25")
    }

    func testLaunchSettingsClampValuesAndSupportAutomaticGraphics() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-launch-settings-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let accountID = UUID()
        let instancesRoot = root.appendingPathComponent("Instances", isDirectory: true)
        let settingsDirectory = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: instancesRoot, accountID: accountID)
            .appendingPathComponent("Library/Roblox")
        let launcher = ParallelRobloxLauncher(instancesRoot: instancesRoot)
        _ = try await launcher.prepareIsolatedEnvironment(for: accountID)

        try await launcher.prepareLaunchSettings(
            RobloxLaunchSettings(
                graphics: .automatic,
                graphicsQuality: 50,
                overridesVolume: true,
                volume: -4
            ),
            for: accountID
        )

        let settingsURL = settingsDirectory.appendingPathComponent("GlobalBasicSettings_13.xml")
        let document = try XMLDocument(data: Data(contentsOf: settingsURL))
        XCTAssertEqual(try settingValue("SavedQualityLevel", in: document), "0")
        XCTAssertEqual(try settingValue("MasterVolume", in: document), "0.0")
    }

    func testRobloxChildEnvironmentDoesNotInheritParentSecrets() {
        let home = URL(fileURLWithPath: "/tmp/ram-test-home", isDirectory: true)
        let temporary = home.appendingPathComponent("tmp", isDirectory: true)
        let environment = ParallelRobloxLauncher.sanitizedChildEnvironment(
            parent: [
                "LANG": "en_US.UTF-8",
                "GITHUB_TOKEN": "must-not-cross",
                "SSH_AUTH_SOCK": "/tmp/private-agent",
                "HTTPS_PROXY": "https://secret.example"
            ],
            homeURL: home,
            temporaryURL: temporary
        )

        XCTAssertEqual(environment["HOME"], home.path)
        XCTAssertEqual(environment["CFFIXED_USER_HOME"], home.path)
        XCTAssertEqual(environment["TMPDIR"], temporary.path + "/")
        XCTAssertEqual(environment["LANG"], "en_US.UTF-8")
        XCTAssertNil(environment["GITHUB_TOKEN"])
        XCTAssertNil(environment["SSH_AUTH_SOCK"])
        XCTAssertNil(environment["HTTPS_PROXY"])
    }

    func testParallelInfoPlistPatchPreservesRobloxMetadata() throws {
        let accountID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let source: [String: Any] = [
            "CFBundleIdentifier": "com.roblox.RobloxPlayer",
            "CFBundleExecutable": "RobloxPlayer",
            "CFBundleVersion": "7330989",
            "LSMultipleInstancesProhibited": true,
            "NSMicrophoneUsageDescription": "Roblox microphone description"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: source, format: .xml, options: 0)
        let patched = try ParallelRobloxLauncher.patchedInfoPlist(
            data,
            accountID: accountID,
            sourceBundleVersion: "7330989"
        )
        let object = try PropertyListSerialization.propertyList(from: patched, options: [], format: nil)
        let info = try XCTUnwrap(object as? [String: Any])
        XCTAssertEqual(info["CFBundleExecutable"] as? String, "RobloxPlayer")
        XCTAssertEqual(info["CFBundleVersion"] as? String, "7330989")
        XCTAssertEqual(
            info["NSMicrophoneUsageDescription"] as? String,
            "Roblox microphone description"
        )
        XCTAssertEqual(info["LSMultipleInstancesProhibited"] as? Bool, false)
        XCTAssertEqual(
            info["CFBundleIdentifier"] as? String,
            ParallelRobloxLauncher.parallelBundleIdentifier
        )
        XCTAssertEqual(info["RAMSourceBundleVersion"] as? String, "7330989")
        XCTAssertEqual(
            info["RAMPreparationVersion"] as? Int,
            ParallelRobloxLauncher.preparationVersion
        )
    }

    func testManagerBundleDeclaresPrivacyUsageForManagedRobloxClients() throws {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let infoURL = repositoryRoot.appendingPathComponent("packaging/Info.plist")
        let data = try Data(contentsOf: infoURL)
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let info = try XCTUnwrap(object as? [String: Any])

        for key in [
            "NSMicrophoneUsageDescription",
            "NSCameraUsageDescription",
            "NSLocalNetworkUsageDescription"
        ] {
            let description = try XCTUnwrap(info[key] as? String, "Missing \(key)")
            XCTAssertFalse(description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    func testManagedClientSettingsDisableMenuBarAndDesktopNotifications() {
        XCTAssertEqual(
            ParallelRobloxLauncher.managedClientSettings,
            [
                "DFFlagEnableMacDesktopNotifications2": false,
                "FFlagEnableMacDesktopNotifications": false,
                "FFlagEnableMacMenuBar": false,
                "FFlagEnableMacMenuBar9": false
            ]
        )
    }

    func testIsolatedEnvironmentHasItsOwnUsableDefaultKeychain() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-keychain-environment-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let accountID = UUID()
        let launcher = ParallelRobloxLauncher(instancesRoot: root)

        var retainedKeychains: [SecKeychain] = []
        defer {
            for keychain in retainedKeychains { _ = SecKeychainDelete(keychain) }
        }
        for attempt in 0..<3 {
            let environment = try await launcher.prepareIsolatedEnvironment(for: accountID)
            let home = try XCTUnwrap(environment["HOME"])
            let keychain = URL(fileURLWithPath: home)
                .appendingPathComponent("Library/Keychains/login.keychain-db")

            XCTAssertTrue(FileManager.default.fileExists(atPath: keychain.path))
            XCTAssertNotEqual(
                keychain.standardizedFileURL.path,
                FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Keychains/login.keychain-db")
                    .standardizedFileURL.path
            )

            let probe = Process()
            probe.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            probe.arguments = [
                "add-generic-password",
                "-a", "Roblox test",
                "-s", "https://www.roblox.com/:SharedROBLOSECURITYForStudio",
                "-w", "test-value"
            ]
            probe.environment = environment
            probe.standardOutput = FileHandle.nullDevice
            probe.standardError = FileHandle.nullDevice
            try probe.run()
            probe.waitUntilExit()
            XCTAssertEqual(probe.terminationStatus, 0)

            // A retained reference reproduces the duplicate-name failure on retry.
            var reference: SecKeychain?
            XCTAssertEqual(SecKeychainOpen(keychain.path, &reference), errSecSuccess)
            retainedKeychains.append(try XCTUnwrap(reference))
            if attempt == 1 {
                // Older builds removed files without releasing the registered Keychain.
                try FileManager.default.removeItem(at: keychain.deletingLastPathComponent())
            }
        }
        XCTAssertEqual(retainedKeychains.count, 3)
    }

    func testPrivateKeychainCleanupRejectsFileSymlink() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ram-keychain-symlink-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        let otherEnvironment = try await launcher.prepareIsolatedEnvironment(for: UUID())
        let otherKeychain = URL(fileURLWithPath: try XCTUnwrap(otherEnvironment["HOME"]))
            .appendingPathComponent("Library/Keychains/login.keychain-db")
        var otherReference: SecKeychain?
        XCTAssertEqual(SecKeychainOpen(otherKeychain.path, &otherReference), errSecSuccess)
        let reference = try XCTUnwrap(otherReference)
        defer { _ = SecKeychainDelete(reference) }

        let accountID = UUID()
        let link = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: root, accountID: accountID)
            .appendingPathComponent("Library/Keychains/login.keychain-db")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: otherKeychain)
        do {
            _ = try await launcher.prepareIsolatedEnvironment(for: accountID)
            XCTFail("Cleanup must reject a Keychain file that points to another account.")
        } catch let error as RobloxLaunchError {
            XCTAssertTrue(error.localizedDescription.contains("symbolic link"))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: otherKeychain.path))
        XCTAssertTrue(try link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
    }

    func testIsolatedEnvironmentRejectsDescendantSymlink() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-symlink-environment-\(UUID().uuidString)", isDirectory: true)
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-symlink-target-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        let accountID = UUID()
        let home = root.appendingPathComponent(accountID.uuidString, isDirectory: true)
            .appendingPathComponent("Home", isDirectory: true)
        try FileManager.default.createDirectory(at: home.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: home, withDestinationURL: outside)

        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        do {
            _ = try await launcher.prepareIsolatedEnvironment(for: accountID)
            XCTFail("Expected a symbolic-link rejection.")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
        }
    }

    func testOfficialLaunchRejectsPreviousAndUnverifiedPlayerPIDs() {
        let existing: Set<Int32> = [101, 102]
        XCTAssertFalse(ParallelRobloxLauncher.canTrackOfficialLaunch(pid: 101, previousPIDs: existing, startedAt: 99))
        XCTAssertFalse(ParallelRobloxLauncher.canTrackOfficialLaunch(pid: 103, previousPIDs: existing, startedAt: nil))
        XCTAssertFalse(ParallelRobloxLauncher.canTrackOfficialLaunch(pid: -1, previousPIDs: existing, startedAt: 99))
        XCTAssertTrue(ParallelRobloxLauncher.canTrackOfficialLaunch(pid: 103, previousPIDs: existing, startedAt: 99))
    }

    func testStaleCleanupLeavesLinkedRecordAlone() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let other = root.appendingPathComponent("Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let sentinel = Data("unrelated".utf8)
        let record = other.appendingPathComponent("Process.json")
        try sentinel.write(to: record)
        let id = UUID()
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent(id.uuidString), withDestinationURL: other)
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        await launcher.removeStaleCopies()
        XCTAssertEqual(try Data(contentsOf: record), sentinel)
    }

    func testBatchStopClosesSeveralRecordedProcessesPromptly() async throws {
        struct TestProcessRecord: Codable {
            let processIdentifier: Int32
            let applicationPath: String
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-batch-stop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Build a normal executable instead of copying an Apple platform binary.
        let source = root.appendingPathComponent("process.c")
        let fixture = root.appendingPathComponent("process")
        try "#include <unistd.h>\nint main(void) { write(1, \"ready\\n\", 6); sleep(60); return 0; }\n"
            .write(to: source, atomically: true, encoding: .utf8)
        _ = try runCommand("/usr/bin/xcrun", ["clang", source.path, "-o", fixture.path])
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        let accountIDs = [UUID(), UUID(), UUID()]
        var processes: [Process] = []
        defer {
            for process in processes where process.isRunning { process.terminate() }
        }

        for (index, accountID) in accountIDs.enumerated() {
            let accountRoot = root.appendingPathComponent(accountID.uuidString, isDirectory: true)
            let app = accountRoot.appendingPathComponent(
                index == 0 ? "Roblox.app" : "Unmodified/Roblox.app", isDirectory: true
            )
            let executable = app.appendingPathComponent("Contents/MacOS/RobloxPlayer")
            let installer = app.appendingPathComponent(
                "Contents/MacOS/RobloxPlayerInstaller.app/Contents/MacOS/RobloxPlayerInstaller"
            )
            for path in [executable, installer] {
                try FileManager.default.createDirectory(
                    at: path.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try FileManager.default.copyItem(at: fixture, to: path)
                let output = Pipe()
                let process = Process()
                process.executableURL = path
                process.standardOutput = output
                try process.run()
                processes.append(process)
                // Wait for main(), not just exec(), before testing termination.
                XCTAssertEqual(output.fileHandleForReading.readData(ofLength: 6), Data("ready\n".utf8))
                XCTAssertTrue(waitForExecutablePath(
                    processIdentifier: process.processIdentifier, expectedPath: path.path
                ))
                if path == executable {
                    let record = TestProcessRecord(
                        processIdentifier: process.processIdentifier,
                        applicationPath: app.standardizedFileURL.path
                    )
                    try JSONEncoder().encode(record).write(
                        to: accountRoot.appendingPathComponent("Process.json"), options: .atomic
                    )
                }
            }
        }

        // An unrelated installer's matching name must not make it a managed process.
        let outside = root.appendingPathComponent("Unrelated/RobloxPlayerInstaller")
        try FileManager.default.createDirectory(at: outside.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture, to: outside)
        let unrelatedOutput = Pipe()
        let unrelated = Process()
        unrelated.executableURL = outside
        unrelated.standardOutput = unrelatedOutput
        try unrelated.run()
        defer {
            if unrelated.isRunning { unrelated.terminate() }
            unrelated.waitUntilExit()
        }
        XCTAssertEqual(unrelatedOutput.fileHandleForReading.readData(ofLength: 6), Data("ready\n".utf8))
        XCTAssertTrue(waitForExecutablePath(
            processIdentifier: unrelated.processIdentifier, expectedPath: outside.path
        ))

        do {
            try await launcher.verifyRobloxIsStoppedForUpdate()
            XCTFail("An update must not open while a managed player is running.")
        } catch {
            XCTAssertEqual(error as? RobloxLaunchError, .robloxUpdateRequired)
        }
        XCTAssertTrue(processes.allSatisfy(\.isRunning))

        // A second client using the same executable has no association with
        // the selected process record. Stopping the batch must leave it alone.
        let other = Process()
        other.executableURL = processes[0].executableURL
        let otherOutput = Pipe()
        other.standardOutput = otherOutput
        try other.run()
        defer {
            if other.isRunning { other.terminate() }
            other.waitUntilExit()
        }
        XCTAssertEqual(otherOutput.fileHandleForReading.readData(ofLength: 6), Data("ready\n".utf8))

        // A reused PID has a different start time. Leave it alone even if the
        // executable path matches, then restore the real fixture record.
        let recordURL = root.appendingPathComponent(accountIDs[0].uuidString).appendingPathComponent("Process.json")
        let original = try Data(contentsOf: recordURL)
        var stale = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
        stale["startedAtMicroseconds"] = 1
        try JSONSerialization.data(withJSONObject: stale).write(to: recordURL)
        let staleStopped = await launcher.stop(accountID: accountIDs[0])
        XCTAssertFalse(staleStopped)
        XCTAssertTrue(processes[0].isRunning)
        XCTAssertTrue(other.isRunning)
        try original.write(to: recordURL)

        let startedAt = Date()
        let stopped = await launcher.stop(accountIDs: accountIDs)
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertEqual(stopped, Set(accountIDs))
        XCTAssertLessThan(elapsed, 5)
        XCTAssertTrue(unrelated.isRunning)
        XCTAssertTrue(other.isRunning)
        for process in processes { process.waitUntilExit() }
        XCTAssertTrue(processes.allSatisfy { !$0.isRunning })
    }

    func testRecoversReplacementProcessForManagedCopy() async throws {
        try await verifyManagedHandoff(pollBeforeStop: true)
    }

    func testStopRevalidatesManagedHandoffBeforeFirstPoll() async throws {
        try await verifyManagedHandoff(pollBeforeStop: false)
    }

    private func verifyManagedHandoff(pollBeforeStop: Bool) async throws {
        struct TestProcessRecord: Codable { let processIdentifier: Int32; let applicationPath: String }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ram-handoff-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let accountID = UUID()
        let accountRoot = root.appendingPathComponent(accountID.uuidString)
        let app = accountRoot.appendingPathComponent("Unmodified/Roblox.app")
        let executable = app.appendingPathComponent("Contents/MacOS/RobloxPlayer")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = root.appendingPathComponent("process.c")
        try "#include <unistd.h>\nint main(void) { write(1, \"ready\\n\", 6); sleep(60); return 0; }\n".write(to: source, atomically: true, encoding: .utf8)
        _ = try runCommand("/usr/bin/xcrun", ["clang", source.path, "-o", executable.path])
        let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.handoff", "CFBundleExecutable": "RobloxPlayer", "CFBundlePackageType": "APPL"], format: .xml, options: 0)
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        _ = try runCommand("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        let output = Pipe()
        let process = Process()
        process.executableURL = executable
        process.standardOutput = output
        try process.run()
        defer { if process.isRunning { process.terminate() }; process.waitUntilExit() }
        XCTAssertEqual(output.fileHandleForReading.readData(ofLength: 6), Data("ready\n".utf8))
        let record = TestProcessRecord(processIdentifier: Int32.max, applicationPath: app.standardizedFileURL.path)
        try JSONEncoder().encode(record).write(to: accountRoot.appendingPathComponent("Process.json"))
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        if pollBeforeStop {
            let running = await launcher.runningAccountIDs(from: [accountID])
            XCTAssertEqual(running, [accountID])
            let updated = try JSONDecoder().decode(TestProcessRecord.self, from: Data(contentsOf: accountRoot.appendingPathComponent("Process.json")))
            XCTAssertEqual(updated.processIdentifier, process.processIdentifier)
        }
        let stopped = await launcher.stop(accountID: accountID)
        XCTAssertTrue(stopped)
        XCTAssertFalse(process.isRunning)
    }

    func testCancelledRetryStopsBeforeManagedProcessStarts() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        let retry = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try ParallelRobloxLauncher.startManagedProcess(process)
        }
        do {
            try await retry.value
            XCTFail("Cancelled launch reached the executable.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(process.processIdentifier, 0)
    }

    func testCancelledRetryStopsBeforeWorkspaceOpen() async throws {
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let retry = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ParallelRobloxLauncher.open(
                fixture.appendingPathComponent("placeholder"),
                with: fixture.appendingPathComponent("Missing.app"),
                environment: [:]
            )
        }
        do {
            _ = try await retry.value
            XCTFail("Cancelled launch reached the workspace.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testRetryCancellationAfterStartAllowsProcessConfirmation() async throws {
        let retry = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ParallelRobloxLauncher.confirmStartedLaunch {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 1_000_000)
                return 42
            }
        }
        let identifier = try await retry.value
        XCTAssertTrue(retry.isCancelled)
        XCTAssertEqual(identifier, 42)
    }

    func testUpdaterRefusesAnyRunningPlayerOnSharedMac() throws {
        for path in [
            "/Applications/Roblox.app/Contents/MacOS/RobloxPlayer",
            "/Users/fixture/Library/Application Support/Community/Instances/id/Unmodified/Roblox.app/Contents/MacOS/RobloxPlayer",
            "/Users/other/Library/Application Support/Community/Instances/id/Roblox.app/Contents/MacOS/RobloxPlayer",
            "RobloxPlayer"
        ] {
            XCTAssertThrowsError(try ParallelRobloxLauncher.verifyRobloxIsStoppedForUpdate(processes: [42: path])) {
                XCTAssertEqual($0 as? RobloxLaunchError, .robloxUpdateRequired)
            }
        }
        XCTAssertNoThrow(try ParallelRobloxLauncher.verifyRobloxIsStoppedForUpdate(processes: [
            42: "/Applications/RobloxStudio.app/Contents/MacOS/RobloxStudio",
            43: "/tmp/RobloxPlayer/Unrelated"
        ]))
    }

    func testLiveRobloxUpdateWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["RAM_RUN_ROBLOX_UPDATE_DEVICE"] == "1" else {
            throw XCTSkip("Set RAM_RUN_ROBLOX_UPDATE_DEVICE=1 to test the installed Roblox update.")
        }
        let app = ParallelRobloxLauncher.officialApplicationURL
        let latest = try await RobloxAPIClient().currentMacPlayerVersion()
        func installedVersion() throws -> String {
            let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            let info = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
            return try XCTUnwrap(info?["CFBundleShortVersionString"] as? String)
        }
        guard try installedVersion() != latest else { throw XCTSkip("This test needs an outdated Roblox installation.") }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ram-update-device-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        do {
            try await launcher.checkRobloxVersion(openUpdater: true)
            XCTFail("An explicit update must wait for the installer to finish.")
            return
        } catch {
            XCTAssertEqual(error as? RobloxLaunchError, .robloxUpdateOpened)
            guard error as? RobloxLaunchError == .robloxUpdateOpened else { return }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        for _ in 0..<180 {
            if (try? installedVersion()) == latest { break }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        XCTAssertEqual(try installedVersion(), latest)
        _ = try runCommand("/usr/bin/codesign", ParallelRobloxLauncher.officialVerificationArguments(for: app))
    }

    func testLiveOutdatedRobloxDoesNotCreateCopiesWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["RAM_RUN_ROBLOX_VERSION_INTEGRATION"] == "1" else {
            throw XCTSkip("Set RAM_RUN_ROBLOX_VERSION_INTEGRATION=1 to test the installed Roblox version gate.")
        }
        let latest = try await RobloxAPIClient().currentMacPlayerVersion()
        let infoData = try Data(contentsOf: ParallelRobloxLauncher.officialApplicationURL.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: infoData, options: [], format: nil) as? [String: Any]
        let installed = try XCTUnwrap(info?["CFBundleShortVersionString"] as? String)
        guard installed != latest else { throw XCTSkip("This test needs an outdated Roblox installation.") }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ram-version-gate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        for mode in RobloxLaunchMode.allCases {
            let accountID = UUID()
            do {
                _ = try await launcher.launch(
                    builder.makeAppURL(ticket: "invalid-version-gate-test-ticket"),
                    for: accountID, mode: mode
                )
                XCTFail("An outdated Roblox installation must not launch.")
            } catch {
                XCTAssertEqual(error as? RobloxLaunchError, .robloxUpdateRequired)
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    private func waitForExecutablePath(processIdentifier: Int32, expectedPath: String) -> Bool {
        let canonicalExpectedPath = URL(fileURLWithPath: expectedPath)
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
        for _ in 0..<100 {
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
            if proc_pidpath(processIdentifier, &buffer, UInt32(buffer.count)) > 0 {
                let currentPath = URL(fileURLWithPath: String(cString: buffer))
                    .resolvingSymlinksInPath()
                    .standardizedFileURL
                    .path
                if currentPath == canonicalExpectedPath { return true }
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return false
    }

    func testUnmodifiedParallelModeDescribesExactOriginalSignatureCopies() {
        XCTAssertEqual(RobloxLaunchMode.unmodifiedParallel.title, "Unmodified Parallel")
        XCTAssertTrue(RobloxLaunchMode.unmodifiedParallel.detail.contains("byte-identical"))
        XCTAssertTrue(RobloxLaunchMode.unmodifiedParallel.detail.contains("original signature"))
    }

    func testManagedChannelPreferenceIsProcessLocal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ram-channel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("main.swift")
        let executable = root.appendingPathComponent("check")
        let suite = "ram-channel-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set("other-channel", forKey: "www.roblox.com")
        defaults.synchronize()
        defer { defaults.removePersistentDomain(forName: suite) }
        try "import Foundation\nlet value = UserDefaults(suiteName: CommandLine.arguments[1])!.string(forKey: \"www.roblox.com\")\nprint(value == \"\" ? \"normal\" : \"other\")\n".write(to: source, atomically: true, encoding: .utf8)
        _ = try runCommand("/usr/bin/xcrun", ["swiftc", source.path, "-o", executable.path])
        let result = try runCommand(executable.path, [suite] + ParallelRobloxLauncher.managedLaunchArguments)
        XCTAssertEqual(result.trimmingCharacters(in: .whitespacesAndNewlines), "normal")
        XCTAssertEqual(defaults.string(forKey: "www.roblox.com"), "other-channel")
    }

    @MainActor
    func testOfficialUpdateLaunchPassesChannelPreference() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ram-update-arguments-\(UUID().uuidString)")
        let app = root.appendingPathComponent("Probe.app")
        let executable = app.appendingPathComponent("Contents/MacOS/Probe")
        let result = root.appendingPathComponent("result")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "ram-update-arguments-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set("other-channel", forKey: "RobloxChannel")
        defaults.synchronize()
        defer { defaults.removePersistentDomain(forName: suite) }
        let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": suite + ".probe", "CFBundleExecutable": "Probe", "CFBundlePackageType": "APPL", "LSUIElement": true], format: .xml, options: 0)
        try info.write(to: app.appendingPathComponent("Contents/Info.plist"))
        let source = root.appendingPathComponent("main.swift")
        try """
        import Foundation
        let value = UserDefaults(suiteName: \(String(reflecting: suite)))?.string(forKey: "RobloxChannel")
        do { try (value == "production" ? "normal" : "other").write(toFile: \(String(reflecting: result.path)), atomically: false, encoding: .utf8) }
        catch { NSLog("Probe write failed: %@", String(describing: error)) }
        Thread.sleep(forTimeInterval: 1)
        """.write(to: source, atomically: true, encoding: .utf8)
        _ = try runCommand("/usr/bin/xcrun", ["swiftc", source.path, "-o", executable.path])
        _ = try runCommand("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        let configuration = ParallelRobloxLauncher.officialUpdateConfiguration()
        configuration.activates = false
        let running: NSRunningApplication = try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.openApplication(at: app, configuration: configuration) { application, error in
                if let application { continuation.resume(returning: application) }
                else { continuation.resume(throwing: error ?? RobloxLaunchError.openFailed) }
            }
        }
        defer { running.terminate() }
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: result.path) {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertEqual(try String(contentsOf: result, encoding: .utf8), "normal")
        XCTAssertEqual(defaults.string(forKey: "RobloxChannel"), "other-channel")
    }

    func testLiveUnmodifiedAppLaunchWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["RAM_RUN_UNMODIFIED_APP_INTEGRATION"] == "1" else {
            throw XCTSkip("Set RAM_RUN_UNMODIFIED_APP_INTEGRATION=1 to test the windowed app launch.")
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-unmodified-app-\(UUID().uuidString)", isDirectory: true)
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        let accountID = UUID()
        addTeardownBlock {
            _ = await launcher.stop(accountID: accountID)
            try? FileManager.default.removeItem(at: root)
        }
        let url = try builder.makeAppURL(ticket: "invalid-unmodified-integration-ticket")
        _ = try await launcher.launch(url, for: accountID, mode: .unmodifiedParallel)
        let running = await launcher.runningAccountIDs(from: [accountID])
        XCTAssertEqual(running, [accountID])
        let activated = await launcher.bringToFront(accountID: accountID)
        XCTAssertTrue(activated)
    }

    func testLiveConcurrentUnmodifiedLaunchWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["RAM_RUN_UNMODIFIED_INTEGRATION"] == "1" else {
            throw XCTSkip("Set RAM_RUN_UNMODIFIED_INTEGRATION=1 to run the exact-copy integration test.")
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-unmodified-integration-\(UUID().uuidString)", isDirectory: true)
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        let accountIDs = [UUID(), UUID()]
        addTeardownBlock {
            for accountID in accountIDs {
                _ = await launcher.stop(accountID: accountID)
            }
            try? FileManager.default.removeItem(at: root)
        }
        let invalidTicketURL = try builder.makeURL(
            ticket: "invalid-unmodified-integration-ticket",
            placeID: 920587237,
            trackerID: "123456789012",
            launchTime: 1
        )

        let instances = try await withThrowingTaskGroup(of: ParallelRobloxInstance.self) { group in
            for (index, accountID) in accountIDs.enumerated() {
                group.addTask {
                    try await launcher.launch(
                        invalidTicketURL,
                        for: accountID,
                        mode: .unmodifiedParallel,
                        settings: RobloxLaunchSettings(
                            graphics: .manual, graphicsQuality: index + 2, overridesVolume: true,
                            volume: index == 0 ? 0.25 : 0.75
                        )
                    )
                }
            }
            var launched: [ParallelRobloxInstance] = []
            for try await instance in group { launched.append(instance) }
            return launched
        }

        XCTAssertEqual(instances.count, 2)
        XCTAssertEqual(Set(instances.map(\.processIdentifier)).count, 2)
        let runningAfterLaunch = await launcher.runningAccountIDs(from: accountIDs)
        XCTAssertEqual(runningAfterLaunch, Set(accountIDs))
        for (index, accountID) in accountIDs.enumerated() {
            let settings = ParallelRobloxLauncher.isolatedHomeURL(instancesRoot: root, accountID: accountID)
                .appendingPathComponent("Library/Roblox/GlobalBasicSettings_13.xml")
            let document = try XMLDocument(data: Data(contentsOf: settings))
            XCTAssertEqual(try settingValue("SavedQualityLevel", in: document), String(index + 2))
            XCTAssertEqual(try settingValue("MasterVolume", in: document), index == 0 ? "0.25" : "0.75")
        }
        for instance in instances {
            XCTAssertEqual(kill(instance.processIdentifier, 0), 0)
            XCTAssertTrue(instance.applicationURL.path.contains("/Unmodified/Roblox.app"))
            XCTAssertNoThrow(try runCommand(
                "/usr/bin/diff",
                ["-qr", ParallelRobloxLauncher.officialApplicationURL.path, instance.applicationURL.path]
            ))
            XCTAssertNoThrow(try runCommand(
                "/usr/bin/codesign",
                ["--verify", "--deep", "--strict", instance.applicationURL.path]
            ))
            let signature = try runCommand(
                "/usr/bin/codesign",
                ["-d", "--verbose=4", instance.applicationURL.path]
            )
            XCTAssertTrue(signature.contains("TeamIdentifier=\(ParallelRobloxLauncher.officialTeamIdentifier)"))
        }

        for accountID in accountIDs {
            let stopped = await launcher.stop(accountID: accountID)
            XCTAssertTrue(stopped)
        }
        let runningAfterStop = await launcher.runningAccountIDs(from: accountIDs)
        XCTAssertTrue(runningAfterStop.isEmpty)
    }

    func testLiveConcurrentParallelCopyLaunchWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["RAM_RUN_PARALLEL_INTEGRATION"] == "1" else {
            throw XCTSkip("Set RAM_RUN_PARALLEL_INTEGRATION=1 to run the installed-Roblox integration test.")
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ram-parallel-integration-\(UUID().uuidString)", isDirectory: true)
        let launcher = ParallelRobloxLauncher(instancesRoot: root)
        let accountIDs = [UUID(), UUID()]
        addTeardownBlock {
            for accountID in accountIDs {
                _ = await launcher.stop(accountID: accountID)
            }
            await launcher.removeStaleCopies()
            try? FileManager.default.removeItem(at: root)
        }
        let invalidTicketURL = try builder.makeURL(
            ticket: "invalid-integration-test-ticket",
            placeID: 920587237,
            trackerID: "123456789012",
            launchTime: 1
        )

        let instances = try await withThrowingTaskGroup(of: ParallelRobloxInstance.self) { group in
            for accountID in accountIDs {
                group.addTask {
                    try await launcher.launch(
                        invalidTicketURL,
                        for: accountID,
                        mode: .modifiedParallel
                    )
                }
            }
            var launched: [ParallelRobloxInstance] = []
            for try await instance in group { launched.append(instance) }
            return launched
        }
        XCTAssertEqual(instances.count, 2)
        XCTAssertTrue(instances.allSatisfy { $0.processIdentifier > 0 })
        XCTAssertEqual(Set(instances.map(\.processIdentifier)).count, 2)
        let runningAfterLaunch = await launcher.runningAccountIDs(from: accountIDs)
        XCTAssertEqual(runningAfterLaunch, Set(accountIDs))
        for instance in instances {
            XCTAssertEqual(kill(instance.processIdentifier, 0), 0)
        }

        for accountID in accountIDs {
            let stopped = await launcher.stop(accountID: accountID)
            XCTAssertTrue(stopped)
        }
        for _ in 0..<20 {
            if (await launcher.runningAccountIDs(from: accountIDs)).isEmpty { break }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        let runningAfterStop = await launcher.runningAccountIDs(from: accountIDs)
        XCTAssertTrue(runningAfterStop.isEmpty)
        await launcher.removeStaleCopies()
    }
}

private func settingValue(_ name: String, in document: XMLDocument) throws -> String? {
    try document.nodes(
        forXPath: "/roblox/Item[@class='UserGameSettings']/Properties/*[@name='\(name)']"
    ).first?.stringValue
}

@discardableResult
private func runCommand(_ executable: String, _ arguments: [String]) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    process.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(data: data, encoding: .utf8) ?? ""
    guard process.terminationStatus == 0 else {
        throw NSError(
            domain: "RobloxLauncherTests",
            code: Int(process.terminationStatus),
            userInfo: [NSLocalizedDescriptionKey: output]
        )
    }
    return output
}
