import XCTest
@testable import RAMacCore

final class DiagnosticReportTests: XCTestCase {
    func testDefaultReportUsesTheCurrentDevelopmentVersion() {
        let report = DiagnosticReport(checks: [])

        XCTAssertEqual(report.appVersion, AppVersionInfo.currentVersion())
    }

    func testExportOmitsPrivateDetailsFromProviderErrors() async throws {
        let provider = FailingProvider()
        let checks = await DiagnosticService.serviceChecks(for: 12345, social: provider, servers: provider)
        XCTAssertEqual(checks.map(\.id), ["social", "servers"])
        XCTAssertTrue(checks.allSatisfy { $0.status == .warning })
        let data = try DiagnosticReport(checks: checks).exportData()
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("synthetic-private-marker"))
    }

    private struct FailingProvider: RobloxSocialProviding, RobloxPublicServerProviding {
        private struct ServiceError: LocalizedError {
            var errorDescription: String? { "Request to https://example.invalid/?code=synthetic-private-marker failed" }
        }

        func publicServers(placeID: Int64, cursor: String?) async throws -> RobloxPublicServerPage {
            throw ServiceError()
        }
        func friends(of userID: Int64) async throws -> [RobloxSocialUser] { throw ServiceError() }
        func users(for userIDs: [Int64]) async throws -> [RobloxSocialUser] { throw ServiceError() }
        func onlineFriends(of userID: Int64, session: String) async throws -> [RobloxVisibleFriend] {
            throw ServiceError()
        }
        func presences(for userIDs: [Int64], session: String?) async throws -> [RobloxSocialPresence] {
            throw ServiceError()
        }
    }
}
