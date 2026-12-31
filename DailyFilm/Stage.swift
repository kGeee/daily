import XCTest

/// Runs one clip: launches the app on its sample data, tells `video/film.py` when to start and stop
/// recording, and notes when and where each tap happened so the edit can follow along.
///
/// The two sides talk through small files in a folder on the Mac, which Simulator processes can write to:
/// ready-<clip> (here) → rolling-<clip> (film.py is recording) → done-<clip> (here) → saved-<clip> (film.py).
@MainActor
final class Stage {
    let app = XCUIApplication()
    let clip: String
    private let folder: URL
    private var beats: [[String: Any]] = []
    /// Set when the gym redesign ("lift the bar") is in this build.
    var look = "classic"

    init(clip: String, scene: String, hour: Int, weekEndsToday: Bool = false) throws {
        self.clip = clip
        let env = ProcessInfo.processInfo.environment
        guard let path = env["DAILY_FILM_DIR"], !path.isEmpty else {
            throw XCTSkip("Run video/film.py; it starts these tests and does the recording.")
        }
        folder = URL(fileURLWithPath: path, isDirectory: true)
        let zone = Self.zone(forHour: hour)
        zoneName = zone
        app.launchEnvironment = ["DAILY_DEMO": scene, "TZ": zone, "DAILY_DEMO_AI": env["DAILY_DEMO_AI"] ?? "0"]
        let locale = weekEndsToday ? "en_US@fw=" + Self.tomorrow(in: zone) : "en_US"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", locale]
        app.launch()
    }

    private let zoneName: String

    // MARK: Time of day

    /// A fixed-offset time zone where it's `hour` o'clock right now, on a weekday if there's a choice.
    /// The app then shows a morning, an afternoon or an evening whenever you film.
    static func zone(forHour hour: Int, now: Date = Date()) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let here = utc.component(.hour, from: now)
        let offsets = [hour - here, hour - here + 24, hour - here - 24].filter { (-12...14).contains($0) }
        let weekday = offsets.first { !utc.isDateInWeekend(now.addingTimeInterval(Double($0) * 3600)) }
        let offset = weekday ?? offsets.first ?? 0
        // These names count the other way round: Etc/GMT+7 is seven hours behind.
        return offset == 0 ? "Etc/GMT" : "Etc/GMT" + (offset > 0 ? "-" : "+") + String(abs(offset))
    }

    private static func calendar(in zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        return calendar
    }

    /// "mon"…"sun" for tomorrow. A week that starts tomorrow ends today, so the week screens are full.
    private static func tomorrow(in zone: String) -> String {
        let weekday = calendar(in: zone).component(.weekday, from: Date())
        return ["sun", "mon", "tue", "wed", "thu", "fri", "sat"][weekday % 7]
    }

    // MARK: Recording

    /// Records `action`. Everything before this call happens off camera.
    func roll(hold: Double = 1.4, _ action: () throws -> Void) throws {
        pause(1.2)
        let parts = Self.calendar(in: zoneName).dateComponents([.hour, .minute], from: Date())
        let hour = ((parts.hour ?? 9) + 11) % 12 + 1
        let clock = String(format: "%d:%02d", hour, parts.minute ?? 41)
        try write("ready", ["clip": clip, "clock": clock])
        try wait(for: "rolling")
        pause(0.8)
        beat("start")
        var failure: Error?
        do { try action() } catch { failure = error }
        if failure == nil { pause(hold) }
        beat("end")
        // Always say it's done, so the recording stops even when a step failed.
        try write("done", ["clip": clip, "look": look, "ok": failure == nil, "beats": beats])
        try wait(for: "saved")
        if let failure { throw failure }
    }

    private func write(_ name: String, _ object: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try data.write(to: folder.appendingPathComponent("\(name)-\(clip).json"), options: .atomic)
    }

    private func wait(for name: String) throws {
        let file = folder.appendingPathComponent("\(name)-\(clip)").path
        let end = Date().addingTimeInterval(45)
        while !FileManager.default.fileExists(atPath: file) {
            guard Date() < end else { throw Problem("film.py didn't answer (\(name)-\(clip)).") }
            pause(0.05)
        }
    }

    func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Names a moment, so the edit can cut to it whatever its exact time was.
    func beat(_ name: String, at point: CGPoint? = nil) {
        var entry: [String: Any] = ["name": name, "at": Date().timeIntervalSince1970]
        if let point {
            entry["x"] = Double(point.x)
            entry["y"] = Double(point.y)
        }
        beats.append(entry)
    }

    /// Saves the screen as a full-size picture, for the slideshows and the App Store.
    func still(_ name: String) {
        let stills = folder.appendingPathComponent("stills", isDirectory: true)
        try? FileManager.default.createDirectory(at: stills, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: stills.appendingPathComponent(name + ".png"))
    }

    // MARK: Finding and touching

    struct Problem: LocalizedError {
        let text: String
        init(_ text: String) { self.text = text }
        var errorDescription: String? { text }
    }

    func spot(_ text: String) -> XCUIElement { find(text, in: app.descendants(matching: .any)) }
    func button(_ text: String) -> XCUIElement { find(text, in: app.buttons) }

    private func find(_ text: String, in query: XCUIElementQuery) -> XCUIElement {
        query.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @discardableResult
    func need(_ element: XCUIElement, _ what: String, timeout: Double = 8) throws -> XCUIElement {
        guard element.waitForExistence(timeout: timeout) else { throw Problem("\(clip): couldn't find \(what).") }
        return element
    }

    private var screen: CGRect { app.windows.firstMatch.frame }

    /// Scrolls until the element is comfortably on screen, between the status bar and the tab bar.
    func reveal(_ element: XCUIElement, _ what: String) throws {
        try need(element, what)
        for _ in 0..<10 {
            let y = element.frame.midY / screen.height
            if element.isHittable && y > 0.12 && y < 0.8 { return }
            scroll(y >= 0.5 ? 0.3 : -0.3)
        }
        guard element.isHittable else { throw Problem("\(clip): couldn't scroll to \(what).") }
    }

    /// Taps in the middle, and notes when and where.
    func tap(_ element: XCUIElement, _ what: String, beat name: String? = nil, then wait: Double = 0.7) throws {
        try reveal(element, what)
        let frame = element.frame
        let point = CGPoint(x: frame.midX / screen.width, y: frame.midY / screen.height)
        beat(name ?? what, at: point)
        // Held for a moment so the dot can be seen.
        app.coordinate(withNormalizedOffset: CGVector(dx: point.x, dy: point.y)).press(forDuration: 0.09)
        pause(wait)
    }

    func tapTab(_ name: String, then wait: Double = 0.8) throws {
        let tab = try need(app.tabBars.buttons[name].firstMatch, "the \(name) tab")
        let frame = tab.frame
        beat("tab " + name, at: CGPoint(x: frame.midX / screen.width, y: frame.midY / screen.height))
        tab.tap()
        pause(wait)
    }

    /// Scrolls by a share of the screen's height (down the page when positive), slowly enough to read.
    func scroll(_ share: Double, speed: CGFloat = 700) {
        let from = share > 0 ? 0.72 : 0.36
        drag(from: CGVector(dx: 0.5, dy: from), to: CGVector(dx: 0.5, dy: from - share), speed: speed, hold: 0.1)
        pause(0.35)
    }

    func drag(from: CGVector, to: CGVector, speed: CGFloat, hold: Double) {
        app.coordinate(withNormalizedOffset: from)
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: to),
                   withVelocity: XCUIGestureVelocity(rawValue: speed), thenHoldForDuration: hold)
    }

    func type(_ text: String) {
        for character in text {
            app.typeText(String(character))
            pause(0.03)
        }
    }
}
