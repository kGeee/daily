import XCTest
@testable import Daily

final class TesterKeyTests: XCTestCase {
    func testOwnKeyWins() {
        XCTAssertEqual(AIKey.choose(own: "sk-ant-mine", tester: "sk-ant-shared"), "sk-ant-mine")
    }

    func testFallsBackToTesterKey() {
        XCTAssertEqual(AIKey.choose(own: nil, tester: "sk-ant-shared\n"), "sk-ant-shared")
        XCTAssertEqual(AIKey.choose(own: "   ", tester: "sk-ant-shared"), "sk-ant-shared")
    }

    func testIgnoresPlaceholdersAndEmpty() {
        XCTAssertNil(AIKey.choose(own: nil, tester: nil))
        XCTAssertNil(AIKey.choose(own: "", tester: "paste key here"))
    }

    func testSettingsSummaryShowsTesterKey() {
        XCTAssertEqual(SettingsSummary.keyStatus("", testerKey: true), "Tester key")
        XCTAssertEqual(SettingsSummary.keyStatus("sk-ant-1", testerKey: true), "Key added")
    }
}
