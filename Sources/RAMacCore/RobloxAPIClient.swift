import Foundation

public enum RobloxAPIError: LocalizedError, Equatable {
    case invalidSession
    case invalidResponse
    case csrfUnavailable
    case authenticationTicketUnavailable
    case privateServerUnavailable
    case rateLimited(Int?)
    case requestBudgetPaused(Int?)
    case userNotFound
    case server(Int, String)

    public var errorDescription: String? {
        switch self {
        case .invalidSession:
            return "This Roblox session is not valid. Sign in again."
        case .invalidResponse:
            return "Roblox returned a response that this app could not read."
        case .csrfUnavailable:
            return "Roblox did not return the required request token. Sign in again."
        case .authenticationTicketUnavailable:
            return "Roblox did not issue a launch ticket. Try again in a moment."
        case .privateServerUnavailable:
            return "The private server link could not be resolved for this account."
        case .rateLimited(let retryAfter):
            if let retryAfter, retryAfter > 0 {
                return "Roblox is limiting server requests. Try again in \(retryAfter) seconds."
            }
            return "Roblox is limiting server requests. Try again in a minute."
        case .requestBudgetPaused(let retryAfter):
            if let retryAfter, retryAfter > 0 {
                let unit = retryAfter == 1 ? "second" : "seconds"
                return "Server checking is paused to stay within Roblox's request limit. Try again in \(retryAfter) \(unit)."
            }
            return "Server checking is paused to stay within Roblox's request limit. Try again in a minute."
        case .userNotFound:
            return "Roblox could not find that username."
        case .server(let status, let message):
            return "Roblox returned \(status): \(message)"
        }
    }
}

public protocol RobloxAPIProviding: Sendable {
    func authenticatedUser(cookie rawCookie: String) async throws -> RobloxUser
    func avatarURL(userID: Int64) async -> URL?
    func authenticationTicket(cookie rawCookie: String) async throws -> String
    func privateServerAccessCode(placeID: Int64, linkCode: String, cookie rawCookie: String) async throws -> String
    func privateShareLinkResolution(shareCode: String, cookie rawCookie: String) async throws -> RobloxPrivateShareLinkResolution
    func publicServers(placeID: Int64, cursor: String?) async throws -> RobloxPublicServerPage
    func user(named username: String) async throws -> RobloxUserSearchResult
    func presence(userID: Int64) async throws -> RobloxUserPresence
}

public extension RobloxAPIProviding {
    func privateShareLinkResolution(
        shareCode: String,
        cookie rawCookie: String
    ) async throws -> RobloxPrivateShareLinkResolution {
        throw RobloxAPIError.privateServerUnavailable
    }

    func publicServers(placeID: Int64, cursor: String?) async throws -> RobloxPublicServerPage {
        throw RobloxAPIError.invalidResponse
    }

    func user(named username: String) async throws -> RobloxUserSearchResult {
        throw RobloxAPIError.userNotFound
    }

    func presence(userID: Int64) async throws -> RobloxUserPresence {
        throw RobloxAPIError.invalidResponse
    }
}

// Use a per-task delegate so an injected session follows the same policy.
// As in SoftwareUpdateRedirectDelegate, returning nil rejects the redirect.
final class RobloxAPIRedirectPolicy: NSObject, URLSessionTaskDelegate {
    static let shared = RobloxAPIRedirectPolicy()

    static func allows(from original: URL?, to destination: URL?) -> Bool {
        guard let original, let destination,
              let host = original.host?.lowercased(),
              host == "roblox.com" || host.hasSuffix(".roblox.com"),
              destination.host?.lowercased() == host else { return false }
        return [original, destination].allSatisfy {
            $0.scheme?.lowercased() == "https" && ($0.port ?? 443) == 443
                && $0.user == nil && $0.password == nil
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.allows(from: task.originalRequest?.url, to: request.url) ? request : nil)
    }
}

public struct RobloxAPIClient: Sendable {
    private let session: URLSession
    private let publicServerLimiter: PublicServerRequestLimiter
    private let userAgent: String
    private let decoder = JSONDecoder()

    public init(
        session: URLSession? = nil,
        userAgent: String = AppVersionInfo.userAgent(product: "Roblox Account Manager for Mac")
    ) {
        self.userAgent = userAgent
        if let session {
            self.session = session
            publicServerLimiter = PublicServerRequestLimiter()
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.urlCache = nil
            self.session = URLSession(configuration: configuration)
            publicServerLimiter = .shared
        }
    }

    public static func normalizedCookie(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let marker = trimmed.range(of: ".ROBLOSECURITY=") {
            let valueStart = marker.upperBound
            let suffix = trimmed[valueStart...]
            return String(suffix.split(separator: ";", maxSplits: 1).first ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ";"))
    }

    func currentMacPlayerVersion() async throws -> String {
        struct ClientVersion: Decodable { let version: String }

        var request = URLRequest(
            url: URL(string: "https://clientsettingscdn.roblox.com/v2/client-version/MacPlayer")!,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.httpShouldHandleCookies = false
        applyPublicHeaders(to: &request)
        let (data, response) = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
        guard try httpResponse(response).statusCode == 200,
              let payload = try? decoder.decode(ClientVersion.self, from: data),
              payload.version.range(of: #"^[0-9]+(?:\.[0-9]+){3}\z"#, options: .regularExpression) != nil else {
            throw RobloxAPIError.invalidResponse
        }
        return payload.version
    }

    public func authenticatedUser(cookie rawCookie: String) async throws -> RobloxUser {
        let cookie = Self.normalizedCookie(from: rawCookie)
        guard !cookie.isEmpty else { throw RobloxAPIError.invalidSession }
        var request = URLRequest(url: URL(string: "https://users.roblox.com/v1/users/authenticated")!)
        request.httpMethod = "GET"
        applyHeaders(cookie: cookie, to: &request)
        let (data, response) = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
        let http = try httpResponse(response)
        guard http.statusCode == 200 else {
            if http.statusCode == 401 { throw RobloxAPIError.invalidSession }
            throw Self.statusError(http.statusCode)
        }
        do {
            return try decoder.decode(RobloxUser.self, from: data)
        } catch {
            throw RobloxAPIError.invalidResponse
        }
    }

    public func avatarURL(userID: Int64) async -> URL? {
        var components = URLComponents(string: "https://thumbnails.roblox.com/v1/users/avatar-headshot")!
        components.queryItems = [
            URLQueryItem(name: "userIds", value: String(userID)),
            URLQueryItem(name: "size", value: "150x150"),
            URLQueryItem(name: "format", value: "Png"),
            URLQueryItem(name: "isCircular", value: "false")
        ]
        guard let url = components.url,
              let (data, response) = try? await session.data(from: url, delegate: RobloxAPIRedirectPolicy.shared),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let payload = try? decoder.decode(RobloxThumbnailResponse.self, from: data),
              let image = payload.data.first?.imageUrl else { return nil }
        return ManagedAccount.validatedAvatarURL(from: image)
    }

    public func publicServers(placeID: Int64, cursor: String? = nil) async throws -> RobloxPublicServerPage {
        guard placeID > 0 else { throw RobloxLaunchError.invalidPlaceID }
        try await publicServerLimiter.acquirePermit()
        var components = URLComponents(string: "https://games.roblox.com/v1/games/\(placeID)/servers/Public")!
        var queryItems = [
            URLQueryItem(name: "sortOrder", value: "Asc"),
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "excludeFullGames", value: "false")
        ]
        if let cursor, !cursor.isEmpty {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        components.queryItems = queryItems
        var request = URLRequest(url: components.url!)
        applyPublicHeaders(to: &request)
        let data: Data
        let http: HTTPURLResponse
        do {
            let response = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
            data = response.0
            http = try httpResponse(response.1)
            await publicServerLimiter.observe(http)
        } catch {
            await publicServerLimiter.requestFailedBeforeResponse()
            throw error
        }
        try checkDiscoveryStatus(http)
        do {
            return try decoder.decode(RobloxPublicServerPage.self, from: data)
        } catch {
            throw RobloxAPIError.invalidResponse
        }
    }

    public func user(named username: String) async throws -> RobloxUserSearchResult {
        let clean = username.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard !clean.isEmpty else { throw RobloxAPIError.userNotFound }
        var request = URLRequest(url: URL(string: "https://users.roblox.com/v1/usernames/users")!)
        request.httpMethod = "POST"
        applyPublicHeaders(to: &request)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "usernames": [clean],
            "excludeBannedUsers": true
        ])
        let (data, response) = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
        let http = try httpResponse(response)
        try checkDiscoveryStatus(http)
        do {
            let users = try decoder.decode(RobloxUserSearchResponse.self, from: data).data.filter {
                $0.requestedUsername?.caseInsensitiveCompare(clean) == .orderedSame
                    || $0.name.caseInsensitiveCompare(clean) == .orderedSame
            }
            guard users.count == 1, let user = users.first else {
                throw RobloxAPIError.userNotFound
            }
            return user
        } catch let error as RobloxAPIError {
            throw error
        } catch {
            throw RobloxAPIError.invalidResponse
        }
    }

    public func presence(userID: Int64) async throws -> RobloxUserPresence {
        var request = URLRequest(url: URL(string: "https://presence.roblox.com/v1/presence/users")!)
        request.httpMethod = "POST"
        applyPublicHeaders(to: &request)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["userIds": [userID]])
        let (data, response) = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
        let http = try httpResponse(response)
        try checkDiscoveryStatus(http)
        do {
            let presences = try decoder.decode(RobloxPresenceResponse.self, from: data).userPresences.filter {
                $0.userId == userID
            }
            guard presences.count == 1, let presence = presences.first else {
                throw RobloxAPIError.invalidResponse
            }
            return presence
        } catch let error as RobloxAPIError {
            throw error
        } catch {
            throw RobloxAPIError.invalidResponse
        }
    }

    public func authenticationTicket(cookie rawCookie: String) async throws -> String {
        let cookie = Self.normalizedCookie(from: rawCookie)
        guard !cookie.isEmpty else { throw RobloxAPIError.invalidSession }
        let endpoint = URL(string: "https://auth.roblox.com/v1/authentication-ticket/")!
        var challenge = URLRequest(url: endpoint)
        challenge.httpMethod = "POST"
        applyJSONBody(to: &challenge)
        applyHeaders(cookie: cookie, to: &challenge)

        let (_, challengeResponse) = try await session.data(for: challenge, delegate: RobloxAPIRedirectPolicy.shared)
        let first = try httpResponse(challengeResponse)
        if (200...299).contains(first.statusCode) {
            guard let ticket = first.value(forHTTPHeaderField: "rbx-authentication-ticket"), !ticket.isEmpty else {
                throw RobloxAPIError.authenticationTicketUnavailable
            }
            return ticket
        }
        guard first.statusCode == 403, let csrf = first.value(forHTTPHeaderField: "x-csrf-token"), !csrf.isEmpty else {
            if first.statusCode == 401 { throw RobloxAPIError.invalidSession }
            if first.statusCode != 403 {
                throw Self.statusError(first.statusCode)
            }
            throw RobloxAPIError.csrfUnavailable
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        applyJSONBody(to: &request)
        request.setValue(csrf, forHTTPHeaderField: "x-csrf-token")
        applyHeaders(cookie: cookie, to: &request)
        let (_, response) = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
        let http = try httpResponse(response)
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 { throw RobloxAPIError.invalidSession }
            throw Self.statusError(http.statusCode)
        }
        guard let ticket = http.value(forHTTPHeaderField: "rbx-authentication-ticket"), !ticket.isEmpty else {
            throw RobloxAPIError.authenticationTicketUnavailable
        }
        return ticket
    }

    public func privateServerAccessCode(
        placeID: Int64,
        linkCode: String,
        cookie rawCookie: String
    ) async throws -> String {
        var components = URLComponents(string: "https://www.roblox.com/games/\(placeID)")!
        components.queryItems = [URLQueryItem(name: "privateServerLinkCode", value: linkCode)]
        var request = URLRequest(url: components.url!)
        applyHeaders(cookie: Self.normalizedCookie(from: rawCookie), to: &request)
        let (data, response) = try await session.data(for: request, delegate: RobloxAPIRedirectPolicy.shared)
        let http = try httpResponse(response)
        guard (200...299).contains(http.statusCode), let html = String(data: data, encoding: .utf8) else {
            throw RobloxAPIError.privateServerUnavailable
        }
        let pattern = #"Roblox\.GameLauncher\.joinPrivateGame\(\d+\s*,\s*'([^']+)'"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            throw RobloxAPIError.privateServerUnavailable
        }
        return String(html[range])
    }

    public func privateShareLinkResolution(
        shareCode: String,
        cookie rawCookie: String
    ) async throws -> RobloxPrivateShareLinkResolution {
        let cleanCode = shareCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let cookie = Self.normalizedCookie(from: rawCookie)
        guard !cleanCode.isEmpty, cleanCode.count <= 256 else {
            throw RobloxAPIError.privateServerUnavailable
        }
        guard !cookie.isEmpty else { throw RobloxAPIError.invalidSession }

        let endpoint = URL(string: "https://apis.roblox.com/sharelinks/v1/resolve-link")!
        let body = try JSONSerialization.data(withJSONObject: [
            "linkId": cleanCode,
            "linkType": "Server"
        ], options: [.sortedKeys])

        func makeRequest(csrf: String? = nil) -> URLRequest {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let csrf { request.setValue(csrf, forHTTPHeaderField: "x-csrf-token") }
            applyHeaders(cookie: cookie, to: &request)
            return request
        }

        let (challengeData, challengeResponse) = try await session.data(for: makeRequest(), delegate: RobloxAPIRedirectPolicy.shared)
        let first = try httpResponse(challengeResponse)
        let data: Data
        let response: HTTPURLResponse
        if first.statusCode == 403,
           let csrf = first.value(forHTTPHeaderField: "x-csrf-token"),
           !csrf.isEmpty {
            let retried = try await session.data(for: makeRequest(csrf: csrf), delegate: RobloxAPIRedirectPolicy.shared)
            data = retried.0
            response = try httpResponse(retried.1)
        } else {
            data = challengeData
            response = first
        }

        guard (200...299).contains(response.statusCode) else {
            if response.statusCode == 401 { throw RobloxAPIError.invalidSession }
            if response.statusCode == 400 || response.statusCode == 403 || response.statusCode == 404 {
                throw RobloxAPIError.privateServerUnavailable
            }
            if response.statusCode == 429 {
                let retry = response.value(forHTTPHeaderField: "retry-after").flatMap(Int.init)
                throw RobloxAPIError.rateLimited(retry)
            }
            throw Self.statusError(response.statusCode)
        }

        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let invite = object["privateServerInviteData"] as? [String: Any],
              (invite["status"] as? String)?.caseInsensitiveCompare("Valid") == .orderedSame,
              let placeID = Self.int64Value(invite["placeId"]),
              placeID > 0,
              let linkCode = invite["linkCode"] as? String,
              !linkCode.isEmpty else {
            throw RobloxAPIError.privateServerUnavailable
        }
        return RobloxPrivateShareLinkResolution(placeID: placeID, linkCode: linkCode)
    }

    private func applyHeaders(cookie: String, to request: inout URLRequest) {
        request.setValue(".ROBLOSECURITY=\(cookie)", forHTTPHeaderField: "Cookie")
        request.setValue("https://www.roblox.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.roblox.com/", forHTTPHeaderField: "Referer")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
    }

    private func applyPublicHeaders(to request: inout URLRequest) {
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
    }

    private func applyJSONBody(to request: inout URLRequest) {
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }

    private func httpResponse(_ response: URLResponse) throws -> HTTPURLResponse {
        guard let response = response as? HTTPURLResponse else { throw RobloxAPIError.invalidResponse }
        return response
    }

    private func checkDiscoveryStatus(_ response: HTTPURLResponse) throws {
        guard (200...299).contains(response.statusCode) else {
            if response.statusCode == 429 {
                let retry = response.value(forHTTPHeaderField: "retry-after").flatMap(Int.init)
                    ?? response.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Int.init)
                throw RobloxAPIError.rateLimited(retry)
            }
            throw Self.statusError(response.statusCode)
        }
    }

    // Error bodies can echo private request values. Show only a local status description.
    private static func statusError(_ code: Int) -> RobloxAPIError {
        .server(code, HTTPURLResponse.localizedString(forStatusCode: code))
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let value = value as? NSNumber { return value.int64Value }
        if let value = value as? String { return Int64(value) }
        return nil
    }
}

public struct RobloxPrivateShareLinkResolution: Equatable, Sendable {
    public let placeID: Int64
    public let linkCode: String

    public init(placeID: Int64, linkCode: String) {
        self.placeID = placeID
        self.linkCode = linkCode
    }
}

extension RobloxAPIClient: RobloxAPIProviding {}
