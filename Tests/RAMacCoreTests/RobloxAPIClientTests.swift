import Foundation
import XCTest
@testable import RAMacCore

final class RobloxAPIClientTests: XCTestCase {
    override func setUp() {
        super.setUp()
        MockURLProtocol.handler = nil
        MockURLProtocol.requests = []
    }

    func testNormalizesCookieHeaderAndPlainValue() {
        XCTAssertEqual(
            RobloxAPIClient.normalizedCookie(from: "  .ROBLOSECURITY=secret-value; Path=/;  "),
            "secret-value"
        )
        XCTAssertEqual(RobloxAPIClient.normalizedCookie(from: " secret-value; "), "secret-value")
    }

    func testManagedLaunchVersionPreflightUsesPublicVersionAndFailsClosed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let contents = root.appendingPathComponent("Roblox.app/Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let current = #"{"version":"0.736.0.7361346"}"#
        let cases: [(String, String, Int?, RobloxLaunchError?)] = [
            ("0.736.0.7361346", current, 200, nil),
            ("0.735.0.7351131", current, 200, .robloxUpdateRequired),
            ("0.737.0.7370000", current, 200, .robloxUpdateRequired),
            ("0.736.0.7361346", current, 503, .robloxUpdateCheckFailed),
            ("0.736.0.7361346", "{}", 200, .robloxUpdateCheckFailed),
            ("0.736.0.7361346", #"{"version":"not-a-version"}"#, 200, .robloxUpdateCheckFailed),
            ("0.736.0.7361346", current, nil, .robloxUpdateCheckFailed)
        ]
        for (installed, body, status, expectedError) in cases {
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleShortVersionString": installed, "CFBundleVersion": "7361346"],
                format: .xml, options: 0
            )
            try data.write(to: contents.appendingPathComponent("Info.plist"))
            let client = makeClient { request in
                XCTAssertEqual(request.url?.absoluteString, "https://clientsettingscdn.roblox.com/v2/client-version/MacPlayer")
                XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                XCTAssertFalse(request.httpShouldHandleCookies)
                XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
                guard let status else { throw URLError(.notConnectedToInternet) }
                return Self.response(request: request, status: status, body: body)
            }
            let instances = root.appendingPathComponent("Instances")
            let launcher = ParallelRobloxLauncher(instancesRoot: instances, versionClient: client)
            do {
                try await launcher.verifyCurrentOfficialVersion(at: contents.deletingLastPathComponent())
                XCTAssertNil(expectedError)
            } catch {
                XCTAssertNotNil(expectedError)
                XCTAssertEqual(error as? RobloxLaunchError, expectedError)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: instances.path))
            XCTAssertEqual(try Data(contentsOf: contents.appendingPathComponent("Info.plist")), data)
        }
    }

    func testMissingAndCancelledPreflightSkipNetworkAndUpdater() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Roblox.app")
        let client = makeClient { _ in
            XCTFail("A missing or cancelled preflight should not need a network request.")
            throw URLError(.notConnectedToInternet)
        }
        let launcher = ParallelRobloxLauncher(instancesRoot: root.appendingPathComponent("Instances"), versionClient: client)
        let attempts = UpdateAttemptCounter()
        do {
            try await launcher.verifyCurrentOfficialVersion(at: app) { await attempts.open() }
            XCTFail("A missing installation should block the launch.")
        } catch {
            XCTAssertEqual(error as? RobloxLaunchError, .robloxNotInstalled)
        }
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await launcher.verifyCurrentOfficialVersion(at: app) { await attempts.open() }
        }
        do {
            try await cancelled.value
            XCTFail("Cancelled checks cannot report success.")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let count = await attempts.count
        XCTAssertEqual(count, 0)
        XCTAssertTrue(MockURLProtocol.requests.isEmpty)
    }

    func testExplicitUpdateOpensOnceAndKeepsManagedLaunchBlocked() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Roblox.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func setInstalledVersion(_ version: String) throws {
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0
            )
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        }
        let client = makeClient { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            return Self.response(request: request, status: 200, body: #"{"version":"0.736.0.7361346"}"#)
        }
        let launcher = ParallelRobloxLauncher(instancesRoot: root.appendingPathComponent("Instances"), versionClient: client)
        let attempts = UpdateAttemptCounter()
        let open: @Sendable () async throws -> Void = { await attempts.open() }
        try setInstalledVersion("0.735.0.7351131")
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                group.addTask {
                    do {
                        try await launcher.verifyCurrentOfficialVersion(at: app, attemptUpdate: open)
                        XCTFail("The launch must stay blocked until Roblox is current.")
                    } catch {
                        XCTAssertEqual(error as? RobloxLaunchError, .robloxUpdateOpened)
                    }
                }
            }
        }
        let firstCount = await attempts.count
        XCTAssertEqual(firstCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Instances").path))

        do {
            try await launcher.verifyCurrentOfficialVersion(at: app, attemptUpdate: open)
            XCTFail("A retry must remain blocked until Roblox is current.")
        } catch {
            XCTAssertEqual(error as? RobloxLaunchError, .robloxUpdateOpened)
        }
        let retryCount = await attempts.count
        XCTAssertEqual(retryCount, 2)

        try setInstalledVersion("0.736.0.7361346")
        try await launcher.verifyCurrentOfficialVersion(at: app, attemptUpdate: open)
        try setInstalledVersion("0.735.0.7351131")
        for expected in [RobloxLaunchError.untrustedRobloxInstallation, .robloxUpdateRequired, .openFailed] {
            do {
                try await launcher.verifyCurrentOfficialVersion(at: app) { throw expected }
                XCTFail("Update failures must block the launch and allow a later retry.")
            } catch {
                XCTAssertEqual(error as? RobloxLaunchError, expected)
            }
        }
        do {
            try await launcher.verifyCurrentOfficialVersion(at: app, attemptUpdate: open)
            XCTFail("Opening Roblox does not prove the update finished.")
        } catch {
            XCTAssertEqual(error as? RobloxLaunchError, .robloxUpdateOpened)
        }
        let finalCount = await attempts.count
        XCTAssertEqual(finalCount, 3)

        try setInstalledVersion("invalid")
        do {
            try await launcher.verifyCurrentOfficialVersion(at: app, attemptUpdate: open)
            XCTFail("An invalid installed version must not trigger an update.")
        } catch {
            guard let launchError = error as? RobloxLaunchError,
                  case .copyFailed = launchError else { return XCTFail("Unexpected error") }
        }
        let countAfterInvalidVersion = await attempts.count
        XCTAssertEqual(countAfterInvalidVersion, 3)
    }

    func testValidatesAuthenticatedUser() async throws {
        let client = makeClient { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), ".ROBLOSECURITY=secret")
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "User-Agent"),
                "Roblox Account Manager for Mac/1.1.2"
            )
            return Self.response(
                request: request,
                status: 200,
                body: #"{"id":42,"name":"builder","displayName":"Builder"}"#
            )
        }
        let user = try await client.authenticatedUser(cookie: "secret")
        XCTAssertEqual(user, RobloxUser(id: 42, name: "builder", displayName: "Builder"))
    }

    func testAPIRedirectsRequireTheOriginalRobloxHTTPSOrigin() {
        let source = URL(string: "https://users.roblox.com/start")
        XCTAssertTrue(RobloxAPIRedirectPolicy.allows(from: source, to: URL(string: "https://USERS.roblox.com:443/path")))
        for destination in [
            "http://users.roblox.com/path", "https://users.roblox.com:444/path",
            "https://users.roblox.com.invalid/path", "https://roblox.com/path",
            "https://friends.roblox.com/path", "https://user@users.roblox.com/path"
        ] {
            XCTAssertFalse(RobloxAPIRedirectPolicy.allows(from: source, to: URL(string: destination)))
        }
        XCTAssertFalse(RobloxAPIRedirectPolicy.allows(from: nil, to: source))
        XCTAssertFalse(RobloxAPIRedirectPolicy.allows(from: source, to: nil))
    }

    func testTicketRequiresSuccessfulResponseAndOnlyRetriesAForbiddenChallenge() async throws {
        for status in [200, 302, 401, 500] {
            var calls = 0
            let client = makeClient { request in
                calls += 1
                var headers = ["x-csrf-token": "fixture"]
                if status != 200 { headers["rbx-authentication-ticket"] = "ignored" }
                return Self.response(request: request, status: status, headers: headers)
            }
            do {
                _ = try await client.authenticationTicket(cookie: "fixture")
                XCTFail("Expected the unexpected response to be rejected")
            } catch let error as RobloxAPIError {
                if status == 200 { XCTAssertEqual(error, .authenticationTicketUnavailable) }
                if status == 401 { XCTAssertEqual(error, .invalidSession) }
            }
            XCTAssertEqual(calls, 1)
        }
    }

    func testAPIErrorDoesNotDisplayResponseBody() async throws {
        let client = makeClient { request in
            Self.response(request: request, status: 500, body: #"{"errors":[{"message":"fixture-private-value"}]}"#)
        }
        do {
            _ = try await client.authenticatedUser(cookie: "fixture")
            XCTFail("Expected status error")
        } catch let error as RobloxAPIError {
            XCTAssertTrue(error.localizedDescription.contains("500"))
            XCTAssertFalse(error.localizedDescription.contains("fixture-private-value"))
        }
    }

    func testAuthenticationTicketCompletesCSRFChallenge() async throws {
        var call = 0
        let client = makeClient { request in
            call += 1
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://www.roblox.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://www.roblox.com/")
            XCTAssertEqual(Self.bodyData(from: request), Data("{}".utf8))
            if call == 1 {
                return Self.response(
                    request: request,
                    status: 403,
                    headers: ["x-csrf-token": "csrf"]
                )
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-csrf-token"), "csrf")
            return Self.response(
                request: request,
                status: 200,
                headers: ["rbx-authentication-ticket": "launch-ticket"]
            )
        }
        let ticket = try await client.authenticationTicket(cookie: "secret")
        XCTAssertEqual(ticket, "launch-ticket")
        XCTAssertEqual(call, 2)
    }

    func testResolvesCurrentPrivateServerShareLinkForTheAccount() async throws {
        var call = 0
        let client = makeClient { request in
            call += 1
            XCTAssertEqual(request.url?.absoluteString, "https://apis.roblox.com/sharelinks/v1/resolve-link")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), ".ROBLOSECURITY=secret")
            let body = try XCTUnwrap(Self.bodyData(from: request))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
            XCTAssertEqual(object, ["linkId": "share-code", "linkType": "Server"])
            if call == 1 {
                return Self.response(
                    request: request,
                    status: 403,
                    headers: ["x-csrf-token": "csrf"]
                )
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-csrf-token"), "csrf")
            return Self.response(
                request: request,
                status: 200,
                body: #"{"privateServerInviteData":{"status":"Valid","placeId":17625359962,"linkCode":"resolved-private-code","ownerUserId":1,"privateServerId":2,"universeId":3}}"#
            )
        }

        let resolution = try await client.privateShareLinkResolution(
            shareCode: "share-code",
            cookie: "secret"
        )

        XCTAssertEqual(
            resolution,
            RobloxPrivateShareLinkResolution(placeID: 17_625_359_962, linkCode: "resolved-private-code")
        )
        XCTAssertEqual(call, 2)
    }

    func testInvalidPrivateServerShareLinkHasClearError() async {
        let client = makeClient { request in
            Self.response(
                request: request,
                status: 200,
                body: #"{"privateServerInviteData":{"status":"Expired","placeId":null,"linkCode":null}}"#
            )
        }

        do {
            _ = try await client.privateShareLinkResolution(shareCode: "expired", cookie: "secret")
            XCTFail("Expected unavailable private server")
        } catch let error as RobloxAPIError {
            XCTAssertEqual(error, .privateServerUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testLoadsAvatarURL() async {
        let client = makeClient { request in
            XCTAssertEqual(request.url?.host, "thumbnails.roblox.com")
            return Self.response(
                request: request,
                status: 200,
                body: #"{"data":[{"state":"Completed","imageUrl":"https://tr.rbxcdn.com/avatar.png"}]}"#
            )
        }
        let avatar = await client.avatarURL(userID: 42)
        XCTAssertEqual(avatar?.absoluteString, "https://tr.rbxcdn.com/avatar.png")
    }

    func testRejectsAvatarOutsideRobloxCDN() async {
        let client = makeClient { request in
            Self.response(
                request: request,
                status: 200,
                body: #"{"data":[{"state":"Completed","imageUrl":"https://127.0.0.1/avatar.png"}]}"#
            )
        }
        let avatar = await client.avatarURL(userID: 42)
        XCTAssertNil(avatar)
    }

    func testRejectsUsernameResponseForAnotherIdentity() async {
        let client = makeClient { request in
            Self.response(
                request: request,
                status: 200,
                body: #"{"data":[{"requestedUsername":"someone-else","id":156,"name":"someone-else","displayName":"Someone"}]}"#
            )
        }

        do {
            _ = try await client.user(named: "builderman")
            XCTFail("Expected a mismatched identity to be rejected")
        } catch let error as RobloxAPIError {
            XCTAssertEqual(error, .userNotFound)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testRejectsPresenceResponseForAnotherUser() async {
        let client = makeClient { request in
            Self.response(
                request: request,
                status: 200,
                body: #"{"userPresences":[{"userPresenceType":2,"placeId":1818,"gameId":"11111111-2222-3333-4444-555555555555","userId":999}]}"#
            )
        }

        do {
            _ = try await client.presence(userID: 156)
            XCTFail("Expected a mismatched presence to be rejected")
        } catch let error as RobloxAPIError {
            XCTAssertEqual(error, .invalidResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testInvalidSessionHasDirectError() async {
        let client = makeClient { request in
            Self.response(request: request, status: 401, body: #"{"errors":[]}"#)
        }
        do {
            _ = try await client.authenticatedUser(cookie: "expired")
            XCTFail("Expected invalid session")
        } catch let error as RobloxAPIError {
            XCTAssertEqual(error, .invalidSession)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testLoadsPublicServersWithoutSendingAccountCookie() async throws {
        let client = makeClient { request in
            XCTAssertEqual(request.url?.host, "games.roblox.com")
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            XCTAssertEqual(components?.queryItems?.first(where: { $0.name == "limit" })?.value, "100")
            XCTAssertEqual(components?.queryItems?.first(where: { $0.name == "excludeFullGames" })?.value, "false")
            return Self.response(
                request: request,
                status: 200,
                body: #"{"previousPageCursor":null,"nextPageCursor":"next","data":[{"id":"11111111-2222-3333-4444-555555555555","maxPlayers":8,"playing":3,"fps":59.9,"ping":92}]}"#
            )
        }

        let page = try await client.publicServers(placeID: 1818, cursor: nil)
        XCTAssertEqual(page.nextPageCursor, "next")
        XCTAssertEqual(page.data.first?.openSpaces, 5)
    }

    func testLooksUpPublicPlayerPresenceWithoutSendingAccountCookie() async throws {
        var call = 0
        let client = makeClient { request in
            call += 1
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            if call == 1 {
                XCTAssertEqual(request.url?.host, "users.roblox.com")
                return Self.response(
                    request: request,
                    status: 200,
                    body: #"{"data":[{"requestedUsername":"builderman","id":156,"name":"builderman","displayName":"builderman"}]}"#
                )
            }
            XCTAssertEqual(request.url?.host, "presence.roblox.com")
            return Self.response(
                request: request,
                status: 200,
                body: #"{"userPresences":[{"userPresenceType":2,"lastLocation":"Test Place","placeId":1818,"rootPlaceId":1818,"gameId":"11111111-2222-3333-4444-555555555555","universeId":13058,"userId":156}]}"#
            )
        }

        let user = try await client.user(named: "@builderman")
        let presence = try await client.presence(userID: user.id)
        XCTAssertEqual(user.id, 156)
        XCTAssertEqual(presence.placeId, 1818)
        XCTAssertEqual(presence.gameId, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(call, 2)
    }

    func testPublicServerRateLimitHasDirectError() async {
        let client = makeClient { request in
            Self.response(
                request: request,
                status: 429,
                headers: ["x-ratelimit-reset": "12"]
            )
        }

        do {
            _ = try await client.publicServers(placeID: 1818, cursor: nil)
            XCTFail("Expected rate limit")
        } catch let error as RobloxAPIError {
            XCTAssertEqual(error, .rateLimited(12))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPublicServerBudgetStopsTheNextRequestBeforeRobloxReceivesIt() async throws {
        var calls = 0
        let client = makeClient { request in
            calls += 1
            return Self.response(
                request: request,
                status: 200,
                headers: [
                    "x-ratelimit-limit": "3, 3;w=60",
                    "x-ratelimit-remaining": "0",
                    "x-ratelimit-reset": "12"
                ],
                body: #"{"previousPageCursor":null,"nextPageCursor":"next","data":[]}"#
            )
        }

        _ = try await client.publicServers(placeID: 1818, cursor: nil)
        do {
            _ = try await client.publicServers(placeID: 1818, cursor: "next")
            XCTFail("Expected the local request budget to pause")
        } catch let error as RobloxAPIError {
            guard case .requestBudgetPaused(let retryAfter) = error else {
                return XCTFail("Unexpected API error: \(error)")
            }
            XCTAssertNotNil(retryAfter)
            XCTAssertGreaterThanOrEqual(retryAfter ?? 0, 12)
        }
        XCTAssertEqual(calls, 1)
    }

    private func makeClient(
        handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> RobloxAPIClient {
        MockURLProtocol.handler = handler
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return RobloxAPIClient(
            session: URLSession(configuration: configuration),
            userAgent: "Roblox Account Manager for Mac/1.1.2"
        )
    }

    private static func response(
        request: URLRequest,
        status: Int,
        headers: [String: String] = [:],
        body: String = ""
    ) -> (HTTPURLResponse, Data) {
        (
            HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!,
            Data(body.utf8)
        )
    }

    private static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }

        var body = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1_024)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: 1_024)
            guard count > 0 else { break }
            body.append(buffer, count: count)
        }
        return body
    }
}

private actor UpdateAttemptCounter {
    private(set) var count = 0

    func open() async {
        count += 1
        try? await Task.sleep(nanoseconds: 150_000_000)
    }
}

private final class MockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            XCTFail("Missing URL handler")
            return
        }
        do {
            Self.requests.append(request)
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
