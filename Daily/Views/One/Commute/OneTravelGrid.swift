#if os(iOS)
import SwiftUI

/// Your week, there and back. Tapping a trip changes it for every week.
struct OneTravelGrid: View {
    @Environment(\.oneOnFill) private var onFill
    let mix: OneWeekMix
    /// 0 is Monday.
    let today: Int
    @Binding var toast: OneToast?

    /// Monday to Friday, plus a weekend day if you travel on it.
    private var days: [Int] { (0..<7).filter { $0 < 5 || mix.travel(on: $0) != nil } }

    var body: some View {
        let week = days.map { mix.travel(on: $0) }
        let usual = OneCommute.usualMode(week)
        let train = OneCommute.trainName(mix)
        VStack(alignment: .leading, spacing: 12) {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    ForEach(days, id: \.self) { day in dayName(day) }
                }
                GridRow {
                    side("There")
                    ForEach(days, id: \.self) { day in cell(day, back: false, usual: usual) }
                }
                GridRow {
                    side("Back")
                    ForEach(days, id: \.self) { day in cell(day, back: true, usual: usual) }
                }
            }
            OneNote(note(train))
        }
        .padding(.vertical, 12)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func note(_ train: String) -> String {
        let first = "Tap a trip to change it for every week."
        guard let more = OneCommute.trainingNote(mix, train: train) else { return first }
        return first + " " + more
    }

    private func side(_ text: String) -> some View {
        Text(text).font(.daily(size: 13, weight: .bold)).fixedSize()
    }

    private func dayName(_ day: Int) -> some View {
        Text(Calendar.current.shortWeekdaySymbols[(day + 1) % 7])
            .font(.daily(size: 13, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.bottom, 3)
            .overlay(alignment: .bottom) {
                if day == today {
                    Rectangle().fill(onFill ? Palette.heroOn : Palette.ink).frame(height: 2.5)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    // MARK: A trip

    private func cell(_ day: Int, back: Bool, usual: CommuteMode?) -> some View {
        let travel = mix.travel(on: day)
        let mode = back ? travel?.back : travel?.out
        let style = look(of: mode, usual: usual)
        let walks = back && mix.walksHome(on: day)
        return Menu {
            ForEach(options(day, back: back)) { option in
                Button { pick(option, day: day, back: back) } label: { Label(option.title, systemImage: option.symbol) }
            }
            Divider()
            Button { pick(.remote, day: day, back: back) } label: {
                Label(CommuteMode.remote.title, systemImage: CommuteMode.remote.symbol)
            }
            if travel != nil {
                Button { takeOff(day) } label: { Label("Day off", systemImage: "sun.max") }
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: walks ? "figure.walk" : (mode?.symbol ?? "minus"))
                    .font(.daily(size: 16, weight: .semibold))
                    .frame(height: 18)
                Text(walks ? "On foot" : (mode.map { OneWeekMix.name(of: $0) } ?? "Off"))
                    .font(.daily(size: 13, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(style.ink)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(style.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(style.line, lineWidth: 1.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(day, back: back, mode: mode))
        .accessibilityHint("Changes this trip")
    }

    private struct Look {
        var fill = Color.clear
        var ink: Color
        var line = Color.clear
    }

    /// Your usual way is quiet, other ways stand out, and home or off is only an outline.
    private func look(of mode: CommuteMode?, usual: CommuteMode?) -> Look {
        guard let mode, mode != .remote else {
            if onFill { return Look(ink: Palette.heroOn.opacity(0.85), line: Palette.heroOn.opacity(0.25)) }
            return Look(ink: Palette.muted, line: Palette.line)
        }
        if mode == usual {
            if onFill { return Look(fill: Palette.heroOn.opacity(0.18), ink: Palette.heroOn) }
            return Look(fill: Palette.circle, ink: Palette.ink)
        }
        if onFill { return Look(fill: Palette.heroOn, ink: Palette.spotRide) }
        return Look(fill: Palette.spotRide, ink: Palette.heroOn)
    }

    private func spoken(_ day: Int, back: Bool, mode: CommuteMode?) -> String {
        let name = Calendar.current.weekdaySymbols[(day + 1) % 7]
        let trip = back ? ", back: " : ", there: "
        return name + trip + (mode?.title ?? "Day off")
    }

    private func options(_ day: Int, back: Bool) -> [CommuteMode] {
        var list = mix.modes.filter { $0 != .remote }
        if list.isEmpty { list = CommuteMode.allCases.filter { $0 != .remote } }
        guard back, let steps = mix.steps(on: day) else { return list }
        return list.filter { mix.leavesInTime($0, in: steps) }
    }

    private func pick(_ mode: CommuteMode, day: Int, back: Bool) {
        let now = mix.travel(on: day)
        var out = now?.out ?? .remote
        var home = now?.back ?? .remote
        if back { home = mode } else { out = mode }
        // Working from home, and a first trip on a day without any, go both ways.
        if mode == .remote || now == nil || (now?.out == .remote && now?.back == .remote) {
            out = mode
            home = mode
        }
        guard now?.out != out || now?.back != home else { return }
        let undo = DayMix.undoable { DayMix.setTravel(out: out, back: home, on: day) }
        toast = OneToast(Calendar.current.weekdaySymbols[(day + 1) % 7] + " changed", undo: undo)
    }

    private func takeOff(_ day: Int) {
        let undo = DayMix.undoable { DayMix.setOff(on: day) }
        toast = OneToast(Calendar.current.weekdaySymbols[(day + 1) % 7] + " is off", undo: undo)
    }
}
#endif
