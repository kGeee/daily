import XCTest
@testable import Daily

final class AIAccessTests: XCTestCase {
    private let proxy = ProxyConfig(url: URL(string: "https://daily-ai.example.workers.dev")!, token: "tok")

    func testOwnKeySkipsProButNeedsConsent() {
        XCTAssertEqual(AIAccess.decide(ownKey: "sk-ant-mine", testerKey: nil, proxy: nil, isPro: false, consented: false),
                       .needsConsent)
        XCTAssertEqual(AIAccess.decide(ownKey: "sk-ant-mine", testerKey: "sk-ant-t", proxy: proxy, isPro: false, consented: true),
                       .allowed(.direct(key: "sk-ant-mine")))
    }

    func testProComesBeforeConsent() {
        XCTAssertEqual(AIAccess.decide(ownKey: nil, testerKey: nil, proxy: proxy, isPro: false, consented: false), .needsPro)
        XCTAssertEqual(AIAccess.decide(ownKey: nil, testerKey: nil, proxy: proxy, isPro: true, consented: false), .needsConsent)
    }

    func testProxyBeatsTesterKey() {
        XCTAssertEqual(AIAccess.decide(ownKey: nil, testerKey: "sk-ant-t", proxy: proxy, isPro: true, consented: true),
                       .allowed(.proxy(proxy)))
        XCTAssertEqual(AIAccess.decide(ownKey: nil, testerKey: "sk-ant-t", proxy: nil, isPro: true, consented: true),
                       .allowed(.direct(key: "sk-ant-t")))
    }

    func testNothingConfigured() {
        XCTAssertEqual(AIAccess.decide(ownKey: "  ", testerKey: nil, proxy: nil, isPro: true, consented: true), .unavailable)
    }

    func testAppStoreBuildsNeverUseAKey() {
        XCTAssertEqual(BuildChannel.from(isDebug: true, receiptName: nil), .development)
        XCTAssertEqual(BuildChannel.from(isDebug: false, receiptName: "sandboxReceipt"), .testFlight)
        XCTAssertEqual(BuildChannel.from(isDebug: false, receiptName: "receipt"), .appStore)
        XCTAssertEqual(BuildChannel.from(isDebug: false, receiptName: nil), .appStore)
        XCTAssertFalse(BuildChannel.appStore.allowsOwnKey)
        XCTAssertFalse(BuildChannel.appStore.allowsTesterKey)
        XCTAssertTrue(BuildChannel.testFlight.allowsTesterKey)
    }

    func testProxyConfigParse() {
        let c = ProxyConfig.parse("# Daily server\nhttps://daily-ai.example.workers.dev\n  abc123  \n")
        XCTAssertEqual(c?.token, "abc123")
        XCTAssertEqual(c?.messagesURL.absoluteString, "https://daily-ai.example.workers.dev/v1/messages")
        XCTAssertNil(ProxyConfig.parse("http://insecure.example.com\nabc"), "Only https")
        XCTAssertNil(ProxyConfig.parse("https://daily-ai.example.workers.dev"), "Needs a token")
        XCTAssertNil(ProxyConfig.parse(""))
    }
}

final class PaywallMathTests: XCTestCase {
    func testSavings() {
        XCTAssertEqual(PaywallMath.savingsPercent(yearly: Decimal(string: "49.99")!, monthly: Decimal(string: "9.99")!), 58)
        XCTAssertEqual(PaywallMath.savingsPercent(yearly: 120, monthly: 10), 0)
        XCTAssertEqual(PaywallMath.savingsPercent(yearly: 200, monthly: 10), 0, "Never negative")
        XCTAssertEqual(PaywallMath.savingsPercent(yearly: 10, monthly: 0), 0)
    }

    func testTrialTimeline() {
        let start = day(0, hour: 9)
        let t = PaywallMath.trialTimeline(start: start, trialDays: 7)
        XCTAssertEqual(t.today, start)
        XCTAssertEqual(t.reminder, day(5, hour: 9))
        XCTAssertEqual(t.ends, day(7, hour: 9))
    }
}

final class OnboardingFlowTests: XCTestCase {
    func testProtein() {
        XCTAssertEqual(SetupAnswers.protein(weightLb: 170, goals: []), 135)
        XCTAssertEqual(SetupAnswers.protein(weightLb: 170, goals: [.train]), 170)
        XCTAssertEqual(SetupAnswers.protein(weightLb: 10, goals: []), 65, "Weight is clamped to 80 lb")
    }

    func testAtMostThreeGoals() {
        var a = SetupAnswers()
        a.toggle(.commute); a.toggle(.protein); a.toggle(.focus); a.toggle(.cook)
        XCTAssertEqual(a.goals, [.commute, .protein, .focus])
        a.toggle(.protein)
        XCTAssertEqual(a.goals, [.commute, .focus])
        a.toggle(.train)
        XCTAssertTrue(a.gym, "Picking training turns on gym days")
    }

    func testPreviewDay() {
        XCTAssertEqual(SetupFlow.previewDay(week: ["drive", "drive", "off", "off", "off", "off", "off"]), 1)
        XCTAssertEqual(SetupFlow.previewDay(week: ["drive", "off", "bike", "off", "off", "off", "off"]), 0)
        XCTAssertNil(SetupFlow.previewDay(week: Array(repeating: DayPlanner.off, count: 7)))
    }

    func testPaywallSkip() {
        XCTAssertTrue(SetupFlow.skipsPaywall(isPro: true, ownKey: nil))
        XCTAssertTrue(SetupFlow.skipsPaywall(isPro: false, ownKey: "sk-ant-mine"))
        XCTAssertFalse(SetupFlow.skipsPaywall(isPro: false, ownKey: " "))
        // A build without Pro (free 1.0) never shows the paywall.
        XCTAssertTrue(SetupFlow.skipsPaywall(isPro: false, ownKey: nil, offered: false))
        XCTAssertFalse(SetupFlow.skipsPaywall(isPro: false, ownKey: nil, offered: true))
    }

    func testAIOfferNeedsABundledRouteToClaude() {
        XCTAssertFalse(AIOffer.shows(hasProxy: false, hasTesterKey: false))
        XCTAssertTrue(AIOffer.shows(hasProxy: true, hasTesterKey: false))
        XCTAssertTrue(AIOffer.shows(hasProxy: false, hasTesterKey: true))
    }

    func testApplySavesFoodTargetsAndGoals() {
        resetPrefs()
        defer { resetPrefs() }
        var a = SetupAnswers()
        a.modes = [.drive]
        a.week = ["drive", "drive", "drive", "drive", "drive", "off", "off"]
        a.goals = [.train, .cook]
        a.bodyWeight = 180
        a.eatOutPerWeek = 3
        Setup.apply(a)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: Pref.proteinGoal), 180)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: Pref.eatOutGoal), 3)
        XCTAssertEqual(SetupGoal.saved(), [.train, .cook])
    }
}

final class LaunchUITests: XCTestCase {
    func testTimelineFoldNeedsTwoFinishedBlocks() {
        let now = day(0, hour: 12)
        let one = [(id: "a", start: day(0, hour: 8), end: Optional(day(0, hour: 9)), done: true),
                   (id: "b", start: day(0, hour: 13), end: Optional(day(0, hour: 14)), done: true)]
        XCTAssertEqual(TimelineFold.folded(one, now: now), [], "Only one block is done and over")
        let two = one + [(id: "c", start: day(0, hour: 10), end: nil, done: true),
                         (id: "d", start: day(0, hour: 7), end: Optional(day(0, hour: 8)), done: false)]
        XCTAssertEqual(TimelineFold.folded(two, now: now), ["a", "c"])
    }

    func testCalendarClash() {
        func item(_ id: String, _ h1: Int, _ h2: Int, allDay: Bool = false) -> CalendarItem {
            CalendarItem(id: id, title: id, start: day(0, hour: h1), end: day(0, hour: h2), isAllDay: allDay,
                         location: "", calendarTitle: "Work")
        }
        let items = [item("late", 17, 18), item("standup", 15, 16), item("holiday", 0, 23, allDay: true)]
        XCTAssertEqual(CalendarBlocks.clash(items, from: day(0, hour: 15, minute: 30), to: day(0, hour: 17, minute: 30))?.id,
                       "standup")
        XCTAssertNil(CalendarBlocks.clash(items, from: day(0, hour: 12), to: day(0, hour: 15)), "Touching isn't a clash")
    }

    func testWeekTabOpensThePlanGroupFirst() {
        XCTAssertEqual(AddGroup.ordered(for: .week).first, .plan)
    }

    func testThisWeekIsSevenDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let days = WeekView.thisWeek(now: day(3, hour: 10), calendar: cal)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first, cal.startOfDay(for: day(0)))
    }
}
