#if os(iOS)
import SwiftUI

enum OneSetupAccess { case ask, on, refused }

/// A soft square with a symbol, in the color of what it stands for.
private struct OneSetupIcon: View {
    let symbol: String
    let color: Color
    let tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.daily(size: 18, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 44, height: 44)
            .background(tint, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Something you can add to your day, with a line around it when it's on.
struct OneSetupChoice: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color
    let tint: Color
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            OneRow(title, detail: detail) {
                OneSetupIcon(symbol: symbol, color: color, tint: tint)
            } trail: {
                OneCheck(on: isOn, color: Palette.ink)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 5)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(isOn ? Palette.ink : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Something iPhone asks you about, with its own Allow button.
struct OneSetupAllow: View {
    let title: String
    let detail: String
    let symbol: String
    let color: Color
    let tint: Color
    let access: OneSetupAccess
    let onAllow: () -> Void

    var body: some View {
        OneRow(title, detail: detail) {
            OneSetupIcon(symbol: symbol, color: color, tint: tint)
        } trail: {
            if access == .ask {
                Button("Allow", action: onAllow)
                    .buttonStyle(SpotPillStyle(fill: Palette.ink, ink: Palette.bg))
                    .accessibilityLabel("Allow " + title)
            } else {
                Text(access == .on ? "On" : "Off")
                    .font(.daily(size: 15, weight: .bold))
                    .foregroundStyle(Palette.muted)
                    .padding(.trailing, 8)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 5)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// One line of the finished day: the time, a round symbol, and what it is.
struct OneSetupLine: View {
    let line: OneSetup.Line

    private var colors: (ink: Color, tint: Color) {
        switch line.kind {
        case .meal: return (Palette.foodText, Palette.foodTint)
        case .workout: return (Palette.gymText, Palette.gymTint)
        case .ride: return (Palette.commuteText, Palette.commuteTint)
        case .event: return (Palette.general, Palette.generalTint)
        case .work, .quiet: return (Palette.ink, Palette.circle)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(ClockTime(minutes: line.time).label)
                .font(.daily(size: 14))
                .monospacedDigit()
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 66, alignment: .leading)
            OneRow(line.title, detail: line.detail) {
                OneIcon(line.symbol, color: colors.ink, tint: colors.tint)
            } trail: {
                EmptyView()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// How you get there and back, Monday to Friday. Tapping a trip changes it to the next way you use.
struct OneSetupWeek: View {
    @Binding var draft: OneSetup.Draft

    var body: some View {
        OneCard(spacing: 6) {
            HStack(spacing: 5) {
                rowName("")
                ForEach(0..<5, id: \.self) { index in
                    Text(shortName(index))
                        .font(.daily(size: 13, weight: .bold))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 10)
            .accessibilityHidden(true)
            HStack(spacing: 5) {
                rowName("There")
                ForEach(0..<5, id: \.self) { index in
                    trip(draft.days[index].out, label: OneSetup.weekdayNames[index] + ", there") { draft.tapOut(index) }
                }
            }
            HStack(spacing: 5) {
                rowName("Back")
                ForEach(0..<5, id: \.self) { index in
                    trip(draft.days[index].back, label: OneSetup.weekdayNames[index] + ", back") { draft.tapBack(index) }
                }
            }
            OneNote("Tap a trip to change it. You can switch any day later, too.")
                .padding(.vertical, 8)
        }
    }

    private func shortName(_ index: Int) -> String { String(OneSetup.weekdayNames[index].prefix(3)) }

    private func rowName(_ text: String) -> some View {
        Text(text)
            .font(.daily(size: 13, weight: .bold))
            .foregroundStyle(Palette.muted)
            .frame(width: 42, alignment: .leading)
    }

    private func trip(_ mode: CommuteMode?, label: String, action: @escaping () -> Void) -> some View {
        let word: String = mode.map { OneSetup.word($0) } ?? "Off"
        let look = colors(mode)
        return Button {
            withAnimation(.snappy) { action() }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: mode == .remote ? "house" : (mode?.symbol ?? "minus"))
                    .font(.daily(size: 16, weight: .semibold))
                    .frame(height: 20)
                Text(word)
                    .font(.daily(size: 12, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(look.ink)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(look.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(look.line, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(word)
    }

    /// Your first way is light blue and the others solid, so a mixed week reads at a glance.
    private func colors(_ mode: CommuteMode?) -> (ink: Color, fill: Color, line: Color) {
        guard let mode, mode != .remote else { return (Palette.muted, Palette.card, Palette.line) }
        if mode == draft.modes.first { return (Palette.commuteText, Palette.commuteTint, Color.clear) }
        return (Palette.onAccent, Palette.commute, Color.clear)
    }
}
#endif
