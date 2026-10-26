import XCTest
@testable import Daily

final class SettingsSummaryTests: XCTestCase {
    func testClock() {
        XCTAssertEqual(SettingsSummary.clock(420), "7:00 AM")
        XCTAssertEqual(SettingsSummary.clock(0), "12:00 AM")
        XCTAssertEqual(SettingsSummary.clock(750), "12:30 PM")
        XCTAssertEqual(SettingsSummary.clock(1410), "11:30 PM")
    }

    func testWeek() {
        XCTAssertEqual(SettingsSummary.week("shuttle,gym,gym,shuttle,caltrain"), "5 workdays · 2 days off")
        XCTAssertEqual(SettingsSummary.week("drive,off,drive,off,drive,off,off"), "3 workdays · 4 days off")
    }

    func testKeyStatus() {
        XCTAssertEqual(SettingsSummary.keyStatus("  "), "Not added")
        XCTAssertEqual(SettingsSummary.keyStatus("sk-ant-123"), "Key added")
    }
}

final class HealthMathTests: XCTestCase {
    private func t(_ minutes: Double) -> Date { Date(timeIntervalSince1970: minutes * 60) }

    func testOverlappingSleepIsCountedOnce() {
        // Watch: 0–420 min, iPhone: 30–450 min, a nap later: 600–630.
        let total = Health.mergedDuration([(t(0), t(420)), (t(30), t(450)), (t(600), t(630))])
        XCTAssertEqual(total, (450 + 30) * 60)
    }

    func testSleepLabel() {
        XCTAssertEqual(Health.sleepLabel(7 * 3600 + 20 * 60), "7h 20m")
    }

    func testStepsEarnABodyPoint() {
        var i = ScoreInputs()
        i.steps = 4000
        i.stepGoal = 8000
        i.gymPlanned = true
        var score = DayScore(i)
        XCTAssertEqual(score.items(in: .body).count, 2)
        XCTAssertEqual(score.points(in: .body), 0)
        i.steps = 9000
        score = DayScore(i)
        XCTAssertEqual(score.points(in: .body), 1)
        XCTAssertNil(DayScore(ScoreInputs()).items(in: .body).first { $0.title.contains("steps") })
    }
}

final class ShareAndVideoTests: XCTestCase {
    func testIngredientPreview() {
        let many = (1...10).map { "Ingredient \($0)" }
        let preview = ShareCard.ingredientPreview(many)
        XCTAssertEqual(preview.count, 8)
        XCTAssertEqual(preview.last, "+ 3 more")
        XCTAssertEqual(ShareCard.ingredientPreview(["salt"]), ["salt"])
    }

    func testClipsAreCappedAtThirtySeconds() {
        XCTAssertEqual(VideoTools.keptDuration(of: 12), 12)
        XCTAssertEqual(VideoTools.keptDuration(of: 95), 30)
        XCTAssertEqual(VideoTools.keptDuration(of: .nan), 0)
    }
}
