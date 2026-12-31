#if os(iOS)
import SwiftUI
import SwiftData

/// How the bar at the bottom looks for the page on screen.
enum OneBarStyle: Equatable {
    case paper
    case fill(Color)
    /// For pages that take the whole screen: a workout, cooking.
    case hidden
}

/// What the whole new look shares: which tab is open, the Add sheet, and how the bar looks.
@Observable
final class OneShell {
    static let tabs: [AppTab] = [.today, .food, .gym]

    var tab: AppTab = .today
    var showAdd = false

    private struct Entry {
        var id: UUID
        var style: OneBarStyle
    }
    private var entries: [Entry] = []

    var bar: OneBarStyle { entries.last?.style ?? .paper }

    func show(_ style: OneBarStyle, id: UUID) {
        entries.removeAll { $0.id == id }
        entries.append(Entry(id: id, style: style))
    }

    func update(_ style: OneBarStyle, id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].style = style
    }

    func drop(_ id: UUID) { entries.removeAll { $0.id == id } }
}

private struct OneBarModifier: ViewModifier {
    let style: OneBarStyle
    @Environment(OneShell.self) private var shell: OneShell?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if shell != nil, style != .hidden { Color.clear.frame(height: OneBar.height + 10) }
            }
            .toolbar(.hidden, for: .tabBar)
            .onAppear { shell?.show(style, id: id) }
            .onChange(of: style) { _, new in shell?.update(new, id: id) }
            .onDisappear { shell?.drop(id) }
    }
}

extension View {
    /// Leaves room for the bar and says how it looks here. `OnePage` does this already.
    func oneBar(_ style: OneBarStyle) -> some View { modifier(OneBarModifier(style: style)) }
}

/// The iPhone app in the One thing look: Today, Food and Train, and a + for everything else.
struct OneRoot: View {
    @State private var shell = OneShell()
    @State private var keyboardUp = false

    var body: some View {
        TabView(selection: $shell.tab) {
            NavigationStack { OneTodayTab() }
                .toolbar(.hidden, for: .tabBar)
                .tag(AppTab.today)
            NavigationStack { OneFoodPage() }
                .toolbar(.hidden, for: .tabBar)
                .tag(AppTab.food)
            NavigationStack { OneTrainPage() }
                .toolbar(.hidden, for: .tabBar)
                .tag(AppTab.gym)
        }
        .overlay(alignment: .bottom) {
            if shell.bar != .hidden, !keyboardUp {
                OneBar(shell: shell).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: shell.bar)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .tint(Palette.ink)
        .environment(shell)
        .environment(\.openTab) { tab in
            guard OneShell.tabs.contains(tab) else { return false }
            shell.tab = tab
            return true
        }
        .sheet(isPresented: $shell.showAdd) {
            OneAddSheet()
                .environment(shell)
                .presentationDragIndicator(.visible)
        }
    }
}

/// Three places in a pill, and the + beside it.
struct OneBar: View {
    static let height: CGFloat = 62
    let shell: OneShell

    private var fill: Color? {
        if case .fill(let color) = shell.bar { return color }
        return nil
    }

    var body: some View {
        let back = fill ?? Palette.bg
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(OneShell.tabs) { tab in button(tab) }
            }
            .padding(4)
            .frame(height: Self.height)
            .background {
                if fill == nil {
                    Capsule().fill(Palette.card).shadow(color: Palette.scrim.opacity(0.12), radius: 14, y: 4)
                } else {
                    Capsule().fill(back).overlay(Capsule().fill(Palette.scrim.opacity(0.24)))
                }
            }
            Button { shell.showAdd = true } label: {
                Image(systemName: "plus")
                    .font(.daily(size: 22, weight: .semibold))
                    .foregroundStyle(fill == nil ? Palette.bg : Palette.spotButtonInk)
                    .frame(width: Self.height, height: Self.height)
                    .background(fill == nil ? Palette.ink : Palette.spotButton, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add")
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background(alignment: .bottom) {
            LinearGradient(colors: [back.opacity(0), back], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func button(_ tab: AppTab) -> some View {
        let on = shell.tab == tab
        return Button { shell.tab = tab } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol).font(.daily(size: 17, weight: .semibold)).frame(height: 20)
                Text(tab.title).font(.daily(size: 12, weight: .bold))
            }
            .foregroundStyle(fill == nil ? (on ? Palette.ink : Palette.muted) : Palette.heroOn)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill == nil ? Palette.circle.opacity(on ? 1 : 0) : Palette.heroOn.opacity(on ? 0.2 : 0), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Today, Week and Month

/// The first tab: the day, the week or the month.
struct OneTodayTab: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(OneShell.self) private var shell: OneShell?
    @State private var zoom: OneZoom = .day
    /// Opened by "See the trip" on the Lock Screen.
    @State private var showTrip = false

    var body: some View {
        Group {
            switch zoom {
            case .day: OneThingView(zoom: $zoom)
            case .week: OneWeekPage(zoom: $zoom)
            case .month: OneMonthPage(zoom: $zoom)
            }
        }
        .navigationDestination(isPresented: $showTrip) { OneCommutePage() }
        .onAppear(perform: openTrip)
        .onChange(of: scenePhase) { _, phase in if phase == .active { openTrip() } }
        .onReceive(NotificationCenter.default.publisher(for: TripRequest.asked)) { _ in openTrip() }
    }

    private func openTrip() {
        guard TripRequest.take() else { return }
        shell?.tab = .today
        showTrip = true
    }
}
#endif
