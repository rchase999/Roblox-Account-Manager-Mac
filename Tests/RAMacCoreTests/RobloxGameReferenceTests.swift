import XCTest
@testable import RAMacCore

final class RobloxGameReferenceTests: XCTestCase {
    func testReadsPlaceIDFromNumberAndRobloxGameLinks() {
        XCTAssertEqual(RobloxGameReference.placeID(from: "1818"), 1818)
        XCTAssertEqual(
            RobloxGameReference.placeID(from: "https://www.roblox.com/games/1818/Classic-Crossroads"),
            1818
        )
        XCTAssertEqual(
            RobloxGameReference.placeID(from: "roblox.com/games/1818/Classic-Crossroads?refPageId=test"),
            1818
        )
    }

    func testLocalizedGameAndPrivateServerLinks() {
        for locale in ["es", "fr", "pt-br", "zh-Hans"] {
            let link = "https://www.roblox.com/\(locale)/games/1818/Name?privateServerLinkCode=example"
            XCTAssertEqual(RobloxGameReference.placeID(from: link), 1818)
            XCTAssertEqual(RobloxLaunchURLBuilder.privateServerPlaceID(from: link), 1818)
        }
        for path in ["users/games/1", "en/us/games/1", "es/games/0", "en/games", "pt-br/games/no"] {
            XCTAssertNil(RobloxGameReference.placeID(from: "https://www.roblox.com/\(path)"))
        }
        XCTAssertNil(RobloxGameReference.placeID(from: "https://roblox.com.invalid/es/games/123"))
    }

    func testRejectsLookalikeLinksAndNonGamePages() {
        XCTAssertNil(RobloxGameReference.placeID(from: "https://evilroblox.com/games/1818"))
        XCTAssertNil(RobloxGameReference.placeID(from: "https://user:pass@roblox.com/games/1818"))
        XCTAssertNil(RobloxGameReference.placeID(from: "http://roblox.com/games/1818"))
        XCTAssertNil(RobloxGameReference.placeID(from: "https://roblox.com/users/1818/profile"))
        XCTAssertNil(RobloxGameReference.placeID(from: "not a game"))
    }
}
