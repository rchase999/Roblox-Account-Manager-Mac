import XCTest
@testable import RAMacApp

final class AppGeometryTests: XCTestCase {
    func testLargeSheetFitsWindowedParentOnBothAxes() {
        let preferred = CGSize(width: 820, height: 620)
        for (parent, expected) in [
            (CGSize(width: 800, height: 520), CGSize(width: 768, height: 472)),
            (CGSize(width: 900, height: 600), CGSize(width: 820, height: 552)),
            (CGSize(width: 1024, height: 700), preferred),
            (CGSize(width: 1440, height: 900), preferred)
        ] {
            XCTAssertEqual(AppGeometry.sheetSize(preferred: preferred, parent: parent), expected)
        }
    }

    func testSmallSheetPreservesPreferredSizeBeforeAndAfterMeasurement() {
        let preferred = CGSize(width: 560, height: 400)
        XCTAssertEqual(AppGeometry.sheetSize(preferred: preferred, parent: nil), preferred)
        XCTAssertEqual(AppGeometry.sheetSize(preferred: preferred, parent: .zero), preferred)
        XCTAssertEqual(AppGeometry.sheetSize(
            preferred: preferred, parent: CGSize(width: 800, height: 520)
        ), preferred)
    }

    func testNestedSheetUsesImmediateParentBounds() {
        let preferred = CGSize(width: 820, height: 620)
        let outer = AppGeometry.sheetSize(preferred: preferred, parent: CGSize(width: 800, height: 520))
        XCTAssertEqual(AppGeometry.sheetSize(preferred: preferred, parent: outer), CGSize(width: 736, height: 424))
    }

    func testDetailInsetsPreserveSpaceInNarrowWindows() {
        for width in [800, 900, 1024] {
            let size = CGSize(width: width, height: 600)
            XCTAssertEqual(AppGeometry.detailInset(for: size), AppGeometry.windowEdgeControlInset)
        }
        XCTAssertEqual(AppGeometry.detailInset(for: CGSize(width: 1120, height: 720)), 28)
    }

    func testWindowEdgeInsetKeepsControlAndWindowCornersConcentric() {
        XCTAssertEqual(
            AppGeometry.windowEdgeControlInset + AppGeometry.controlCornerRadius,
            AppGeometry.windowCornerRadius
        )
    }

    func testPanelInsetKeepsControlAndPanelCornersConcentric() {
        XCTAssertEqual(
            AppGeometry.panelEdgeControlInset + AppGeometry.controlCornerRadius,
            AppGeometry.panelCornerRadius
        )
    }
}
