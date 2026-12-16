import XCTest
@testable import RAMacApp

final class FeedbackViewTests: XCTestCase {
    private let metadata = FeedbackMetadata(
        appVersion: "1.2.3",
        build: "123",
        macOSVersion: "macOS 15.6.1",
        processor: "Apple silicon"
    )

    func testDraftUsesCommunityRepositoryAndOnlySelectedMetadata() throws {
        let url = try XCTUnwrap(metadata.issueURL(includesAppVersion: true, includesSystemInformation: false))
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "github.com")
        XCTAssertEqual(url.path, "/rchase999/Roblox-Account-Manager-Mac/issues/new")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems, [URLQueryItem(name: "body", value: "Version 1.2.3 (123)\n\n")])
    }

    func testDraftOmitsAllMetadataWhenBothOptionsAreOff() throws {
        let url = try XCTUnwrap(metadata.issueURL(includesAppVersion: false, includesSystemInformation: false))
        XCTAssertNil(url.query)
    }

    func testSystemInformationCanBeIncludedIndependently() throws {
        let url = try XCTUnwrap(metadata.issueURL(includesAppVersion: false, includesSystemInformation: true))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems, [URLQueryItem(name: "body", value: "macOS 15.6.1, Apple silicon\n\n")])
    }
}
