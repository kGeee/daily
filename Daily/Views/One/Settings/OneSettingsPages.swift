#if os(iOS)
import SwiftUI
import SwiftData

/// What shows on Today: a list of switches.
struct OneExtrasSheet: View {
    var body: some View {
        OnePage("OneExtrasSheet") { OneNote("Coming soon") }
    }
}

/// When your day's fixed points are.
struct OneDayTimesPage: View {
    var body: some View {
        OnePage("OneDayTimesPage") { OneNote("Coming soon") }
    }
}

/// Protein, calories, water and eating out.
struct OneFoodGoalsPage: View {
    var body: some View {
        OnePage("OneFoodGoalsPage") { OneNote("Coming soon") }
    }
}

/// Which calendars Daily reads and writes.
struct OneCalendarsPage: View {
    var body: some View {
        OnePage("OneCalendarsPage") { OneNote("Coming soon") }
    }
}

/// What Daily tells you about.
struct OneRemindersPage: View {
    var body: some View {
        OnePage("OneRemindersPage") { OneNote("Coming soon") }
    }
}

/// Sync, backup, privacy and erasing.
struct OneDataPage: View {
    var body: some View {
        OnePage("OneDataPage") { OneNote("Coming soon") }
    }
}

#endif
