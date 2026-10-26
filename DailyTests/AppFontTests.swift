import XCTest
import SwiftUI
@testable import Daily

final class AppFontTests: XCTestCase {
    func testBundledFontsLoad() {
        AppFont.register()
        #if os(iOS)
        for name in ["BricolageGrotesque-Regular", "BricolageGrotesque-SemiBold", "BricolageGrotesque-Bold",
                     "BricolageGrotesque-ExtraBold", "AtkinsonHyperlegible-Regular", "AtkinsonHyperlegible-Bold"] {
            XCTAssertNotNil(UIFont(name: name, size: 17), name + " should be bundled and registered")
        }
        XCTAssertTrue(UIFont.fontNames(forFamilyName: AppFont.display).count >= 5)
        XCTAssertTrue(UIFont.fontNames(forFamilyName: AppFont.text).count >= 2)
        #endif
    }

    func testHeadingsUseTheDisplayFace() {
        XCTAssertTrue(AppFont.usesDisplay(.headline))
        XCTAssertTrue(AppFont.usesDisplay(.title3))
        XCTAssertFalse(AppFont.usesDisplay(.subheadline))
        XCTAssertFalse(AppFont.usesDisplay(.caption2))
        XCTAssertEqual(AppFont.family(forSize: 28), AppFont.display)
        XCTAssertEqual(AppFont.family(forSize: 13), AppFont.text)
    }
}
