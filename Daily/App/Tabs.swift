import SwiftUI

/// Sections people can put on the iPhone tab bar (pick up to four in Settings; the + sits in the middle).
/// The case order is the order they appear in.
enum AppTab: String, CaseIterable, Identifiable {
    case today, commute, food, recipes, restaurants, gym, focus, journal, month, week
    var id: String { rawValue }

    static let key = "pref.tabs"
    static let maxCount = 4
    static let standard: [AppTab] = [.today, .food, .gym, .week]

    /// How many tabs go left of the + (the rest go right).
    static func leftCount(_ count: Int) -> Int { (count + 1) / 2 }

    var title: String {
        switch self {
        case .today: return "Today"
        case .commute: return "Commute"
        case .gym: return "Train"
        case .food: return "Food"
        case .recipes: return "Recipes"
        case .restaurants: return "Restaurants"
        case .journal: return "Journal"
        case .month: return "Month"
        case .focus: return "Focus"
        case .week: return "Week"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "clock"
        case .commute: return "bus"
        case .gym: return "dumbbell"
        case .food: return "fork.knife"
        case .recipes: return "book.closed"
        case .restaurants: return "mappin.and.ellipse"
        case .journal: return "book.pages"
        case .month: return "calendar"
        case .focus: return "timer"
        case .week: return "chart.bar"
        }
    }

    /// Where else it lives, for the Settings footer.
    var alsoIn: String? {
        switch self {
        case .recipes, .restaurants: return "Food"
        case .journal, .month: return "Today and Week"
        case .focus: return "Week"
        case .commute: return "Today (tap a commute block)"
        default: return nil
        }
    }

    /// Saved choice → tabs in a fixed order. Unknown names are skipped, at most four are kept,
    /// and nothing saved (or nothing valid) means the standard five.
    static func parse(_ raw: String) -> [AppTab] {
        let picked = Set(raw.split(separator: ",").compactMap { AppTab(rawValue: String($0)) })
        let ordered = allCases.filter { picked.contains($0) }.prefix(maxCount)
        return ordered.isEmpty ? standard : Array(ordered)
    }

    static func encode(_ tabs: [AppTab]) -> String {
        tabs.map(\.rawValue).joined(separator: ",")
    }

    /// Turning a tab on or off: never more than four, never fewer than one.
    static func toggled(_ tab: AppTab, in current: [AppTab]) -> [AppTab] {
        if current.contains(tab) {
            return current.count > 1 ? current.filter { $0 != tab } : current
        }
        guard current.count < maxCount else { return current }
        let picked = Set(current + [tab])
        return allCases.filter { picked.contains($0) }
    }
}

/// Recipes as its own page (for the tab bar or the Mac sidebar).
struct RecipesPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(eyebrow: "Food", title: "Recipes")
                RecipesSection()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
    }
}

/// Restaurants as its own page (for the tab bar or the Mac sidebar).
struct RestaurantsPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(eyebrow: "Food", title: "Restaurants")
                RestaurantsSection()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
    }
}

/// Settings → Tab bar: tick up to four.
struct TabBarSettingsSection: View {
    @AppStorage(AppTab.key) private var tabsRaw = ""

    var body: some View {
        let tabs = AppTab.parse(tabsRaw)
        Section {
            ForEach(AppTab.allCases) { tab in
                let isOn = tabs.contains(tab)
                let full = !isOn && tabs.count >= AppTab.maxCount
                Button {
                    tabsRaw = AppTab.encode(AppTab.toggled(tab, in: tabs))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: tab.symbol)
                            .foregroundStyle(isOn ? Palette.commute : Palette.faint)
                            .frame(width: 24)
                        Text(tab.title)
                            .foregroundStyle(full ? Palette.faint : Palette.ink)
                        Spacer()
                        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isOn ? Palette.commute : Palette.idle)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(full || (isOn && tabs.count == 1))
            }
        } header: {
            Text("Tab bar · \(tabs.count) of \(AppTab.maxCount)")
        } footer: {
            Text("Pick up to four; the + always sits in the middle. Anything you leave off is still there: Recipes and Restaurants are inside Food, Journal, Month and Focus are on Week, and commute details open from a commute block on Today.")
        }
    }
}

/// Moves the iPhone app to another tab. Returns false when that tab isn't on the bar, so the caller
/// can show the page another way.
private struct OpenTabKey: EnvironmentKey {
    static let defaultValue: (AppTab) -> Bool = { _ in false }
}

extension EnvironmentValues {
    var openTab: (AppTab) -> Bool {
        get { self[OpenTabKey.self] }
        set { self[OpenTabKey.self] = newValue }
    }
}
