#if os(iOS)
import SwiftUI

// The pieces every page in the One thing look is built from. Paper pages use the card colors; on a
// page filled with a color the same pieces turn light by themselves (`oneOnFill`).

// MARK: - On color or on paper

private struct OneOnFillKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True inside a page (or card) that's filled with one of the `Palette.spot…` colors.
    var oneOnFill: Bool {
        get { self[OneOnFillKey.self] }
        set { self[OneOnFillKey.self] = newValue }
    }
}

// MARK: - Page

/// A page opened from another one: a small centered title, content that scrolls, and at most one big
/// button that stays put above the bar. Leave `fill` out for a paper page.
struct OnePage<Content: View, Action: View>: View {
    let title: String
    var fill: Color?
    var spacing: CGFloat
    let content: Content
    let action: Action

    init(_ title: String, fill: Color? = nil, spacing: CGFloat = 14,
         @ViewBuilder content: () -> Content, @ViewBuilder action: () -> Action) {
        self.title = title
        self.fill = fill
        self.spacing = spacing
        self.content = content()
        self.action = action()
    }

    var body: some View {
        let back = fill ?? Palette.bg
        let bar: Visibility = fill == nil ? .automatic : .visible
        let scheme: ColorScheme? = fill == nil ? nil : .dark
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if Action.self != EmptyView.self {
                action
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(LinearGradient(colors: [back.opacity(0), back], startPoint: .top, endPoint: .center))
            }
        }
        .foregroundStyle(fill == nil ? Palette.ink : Palette.heroOn)
        .background(back.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(back, for: .navigationBar)
        .toolbarBackground(bar, for: .navigationBar)
        .toolbarColorScheme(scheme, for: .navigationBar)
        .environment(\.oneOnFill, fill != nil)
        .oneBar(fill.map { OneBarStyle.fill($0) } ?? .paper)
    }
}

extension OnePage where Action == EmptyView {
    init(_ title: String, fill: Color? = nil, spacing: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.init(title, fill: fill, spacing: spacing, content: content, action: { EmptyView() })
    }
}

extension View {
    /// The big title of a tab's first page, with something on the right (a gear, Day/Week/Month).
    /// Use with `OnePage("")`.
    func oneHeader<Trailing: View>(_ title: String, subtitle: String? = nil, onFill: Bool = false,
                                   @ViewBuilder trailing: () -> Trailing) -> some View {
        let right = trailing()
        return toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                            .font(.daily(size: 28, weight: .bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle).font(.daily(size: 13, weight: .bold)).opacity(0.75).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    right
                }
                .foregroundStyle(onFill ? Palette.heroOn : Palette.ink)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// The round gear on Food and Train.
struct OneGear: View {
    var body: some View {
        NavigationLink {
            OneSettingsPage()
        } label: {
            Image(systemName: "gearshape")
                .font(.daily(size: 17, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 40, height: 40)
                .background(Palette.card, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }
}

/// How far out you're looking.
enum OneZoom: String, CaseIterable, Identifiable {
    case day, week, month
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Day, Week, Month, on the right of the title.
struct OneZoomControl: View {
    @Binding var zoom: OneZoom
    var onFill = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(OneZoom.allCases) { option in
                let on = option == zoom
                Button { withAnimation(.snappy) { zoom = option } } label: {
                    Text(option.title)
                        .font(.daily(size: 14, weight: .bold))
                        .foregroundStyle(onFill ? Palette.heroOn : (on ? Palette.ink : Palette.muted))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 34)
                        .background(onFill ? Palette.heroOn.opacity(on ? 0.2 : 0) : (on ? Palette.card : Color.clear), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(onFill ? Palette.scrim.opacity(0.18) : Palette.line, in: Capsule())
        .fixedSize()
    }
}

// MARK: - Words

/// A section's name, with an optional quiet link on the right.
struct OneTitle<Link: View>: View {
    let text: String
    let link: Link

    init(_ text: String, @ViewBuilder link: () -> Link) {
        self.text = text
        self.link = link()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .font(.daily(size: 21, weight: .bold))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            link.font(.daily(size: 15, weight: .bold)).opacity(0.75).buttonStyle(.plain)
        }
        .padding(.top, 10)
    }
}

extension OneTitle where Link == EmptyView {
    init(_ text: String) { self.init(text) { EmptyView() } }
}

/// The small label over a group of rows ("Fridge", "Produce").
struct OneLabel: View {
    @Environment(\.oneOnFill) private var onFill
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.daily(size: 14, weight: .bold))
            .foregroundStyle(onFill ? Palette.heroOn.opacity(0.85) : Palette.muted)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A sentence of quiet text.
struct OneNote: View {
    @Environment(\.oneOnFill) private var onFill
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.daily(size: 15))
            .foregroundStyle(onFill ? Palette.heroOn.opacity(0.85) : Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Cards and rows

/// A rounded card of rows. Put `OneDivider()` between rows.
struct OneCard<Content: View>: View {
    @Environment(\.oneOnFill) private var onFill
    var spacing: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content() }
            .padding(.horizontal, 15)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(onFill ? Palette.heroOn.opacity(0.14) : Palette.card,
                        in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// A card filled with one of the spot colors, with light text and pieces inside.
struct OneHeroCard<Content: View>: View {
    let fill: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Palette.heroOn)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .environment(\.oneOnFill, true)
    }
}

struct OneDivider: View {
    @Environment(\.oneOnFill) private var onFill
    var body: some View {
        Rectangle().fill(onFill ? Palette.heroOn.opacity(0.18) : Palette.line).frame(height: 1)
    }
}

/// A row: something on the left, a bold name with a quiet line under it, something on the right.
struct OneRow<Lead: View, Trail: View>: View {
    @Environment(\.oneOnFill) private var onFill
    let title: String
    var detail: String?
    let lead: Lead
    let trail: Trail

    init(_ title: String, detail: String? = nil, @ViewBuilder lead: () -> Lead, @ViewBuilder trail: () -> Trail) {
        self.title = title
        self.detail = detail
        self.lead = lead()
        self.trail = trail()
    }

    var body: some View {
        HStack(spacing: 13) {
            lead
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.daily(size: 17, weight: .bold))
                    .foregroundStyle(onFill ? Palette.heroOn : Palette.ink)
                    .multilineTextAlignment(.leading)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.daily(size: 14))
                        .foregroundStyle(onFill ? Palette.heroOn.opacity(0.85) : Palette.muted)
                        .multilineTextAlignment(.leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            trail
        }
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

extension OneRow where Lead == EmptyView {
    init(_ title: String, detail: String? = nil, @ViewBuilder trail: () -> Trail) {
        self.init(title, detail: detail, lead: { EmptyView() }, trail: trail)
    }
}

extension OneRow where Lead == OneIcon, Trail == OneChevron {
    /// The usual row that opens something. Use as the label of a `NavigationLink` or `Button` with `.buttonStyle(.plain)`.
    init(_ title: String, detail: String? = nil, symbol: String) {
        self.init(title, detail: detail, lead: { OneIcon(symbol) }, trail: { OneChevron() })
    }
}

/// A symbol in a circle.
struct OneIcon: View {
    @Environment(\.oneOnFill) private var onFill
    let symbol: String
    var color: Color?
    var tint: Color?

    init(_ symbol: String, color: Color? = nil, tint: Color? = nil) {
        self.symbol = symbol
        self.color = color
        self.tint = tint
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.daily(size: 16, weight: .semibold))
            .foregroundStyle(onFill ? Palette.heroOn : (color ?? Palette.ink))
            .frame(width: 38, height: 38)
            .background(onFill ? Palette.heroOn.opacity(0.14) : (tint ?? Palette.card2), in: Circle())
            .accessibilityHidden(true)
    }
}

struct OneChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.daily(size: 14, weight: .bold))
            .opacity(0.6)
            .accessibilityHidden(true)
    }
}

/// The round check at the end (or start) of a row.
struct OneCheck: View {
    @Environment(\.oneOnFill) private var onFill
    let on: Bool
    var color: Color = Palette.food

    var body: some View {
        ZStack {
            Circle().strokeBorder(onFill ? Palette.heroOn : (on ? color : Palette.faint), lineWidth: 2)
            if on {
                Circle().fill(onFill ? Palette.heroOn : color)
                Image(systemName: "checkmark")
                    .font(.daily(size: 12, weight: .bold))
                    .foregroundStyle(onFill ? Palette.spotButtonInk : Palette.onAccent)
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

/// A row with a switch.
struct OneSwitch: View {
    @Environment(\.oneOnFill) private var onFill
    let title: String
    var detail: String?
    var symbol: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, symbol: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 13) {
                if let symbol {
                    Image(systemName: symbol).font(.daily(size: 17, weight: .semibold)).frame(width: 26)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.daily(size: 17, weight: .bold))
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.daily(size: 14))
                            .foregroundStyle(onFill ? Palette.heroOn.opacity(0.85) : Palette.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(onFill ? Palette.heroOn.opacity(0.45) : Palette.food)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
    }
}

/// A pill you pick, black when it's on.
struct OneChip: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    init(_ title: String, symbol: String? = nil, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.daily(size: 14, weight: .semibold)) }
                Text(title).font(.daily(size: 15, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(isOn ? Palette.bg : Palette.ink)
            .padding(.horizontal, 15)
            .frame(minHeight: 44)
            .background(isOn ? Palette.ink : Palette.card, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Text buttons under the big one ("Swap", "Skip").
struct OneQuietButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.daily(size: 15, weight: .bold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A small plate for lists and tiles.
struct OneDish: View {
    let name: String
    var size: CGFloat = 46

    var body: some View {
        DishPicture(name: Leftovers.dish(from: name)).frame(width: size, height: size)
    }
}

// MARK: - Sheets

/// The top of a sheet: a big title and a round close button.
struct OneSheetHeader: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.daily(size: 28, weight: .bold)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let detail { OneNote(detail) }
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.daily(size: 14, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 40, height: 40)
                    .background(Palette.card, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.top, 22)
    }
}

// MARK: - A short message with a way back

struct OneToast: Identifiable {
    let id = UUID()
    var text: String
    var undo: (() -> Void)?

    init(_ text: String, undo: (() -> Void)? = nil) {
        self.text = text
        self.undo = undo
    }
}

private struct OneToastModifier: ViewModifier {
    @Binding var toast: OneToast?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast {
                    HStack(spacing: 12) {
                        Text(toast.text).font(.daily(size: 15, weight: .bold)).lineLimit(2)
                        Spacer(minLength: 0)
                        if let undo = toast.undo {
                            Button("Undo") {
                                undo()
                                withAnimation(.snappy) { self.toast = nil }
                            }
                            .buttonStyle(SpotPillStyle(fill: Palette.heroOn.opacity(0.16), ink: Palette.heroOn))
                        }
                    }
                    .foregroundStyle(Palette.heroOn)
                    .padding(.leading, 18)
                    .padding(.trailing, 8)
                    .frame(minHeight: 56)
                    .background(Palette.spotButtonInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 82)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: toast?.id)
            .task(id: toast?.id) {
                guard let id = toast?.id else { return }
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, toast?.id == id else { return }
                toast = nil
            }
    }
}

extension View {
    /// Shows a short message above the bar for five seconds: `toast = OneToast("Logged") { undo }`.
    func oneToast(_ toast: Binding<OneToast?>) -> some View { modifier(OneToastModifier(toast: toast)) }
}
#endif
