#if os(iOS)
import SwiftUI
import SwiftData

/// Which days you train, and when.
struct OneTrainingDaysPage: View {
    @AppStorage("pref.restSeconds") private var restSeconds = 90
    @State private var editing: OneWeekdayPick?
    /// Goes up with every change, so the rows read the week again.
    @State private var changes = 0
    @State private var toast: OneToast?

    var body: some View {
        OneScope { data in page(data) }
            .oneToast($toast)
            .sheet(item: $editing) { pick in
                OneTrainingDaySheet(weekday: pick.id) { time in change(to: time, on: pick.id) }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
    }

    private func page(_ data: OneData) -> some View {
        let _ = changes
        let mix = DayMix.load()
        let times: [ClockTime?] = (0..<7).map { day in mix.training(on: day).map { ClockTime(minutes: $0) } }
        let count = times.filter { $0 != nil }.count
        return OnePage("Training days") {
            OneTitle("Your usual week")
            OneCard {
                ForEach(0..<7, id: \.self) { weekday in
                    if weekday > 0 { OneDivider() }
                    row(weekday, time: times[weekday], data)
                }
            }
            OneNote(count == 0 ? "Tap a day to train on it. Daily picks the workout and plans food around it."
                    : "Your workouts take turns, so the one on a day can change from week to week.")
            restTimer
        }
    }

    private func row(_ weekday: Int, time: ClockTime?, _ data: OneData) -> some View {
        Button { editing = OneWeekdayPick(id: weekday) } label: {
            HStack(spacing: 10) {
                Text(OneWeekdayPick.name(weekday))
                    .font(.daily(size: 17, weight: .bold))
                    .frame(width: 116, alignment: .leading)
                Text(time == nil ? "Rest" : (workout(on: weekday, data) ?? "Training"))
                    .font(.daily(size: 17, weight: .bold))
                    .foregroundStyle(time == nil ? Palette.muted : Palette.gymText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if let time { Text(time.label).font(.daily(size: 15)).foregroundStyle(Palette.muted) }
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes whether and when you train")
    }

    /// The workout whose turn it is the next time this weekday comes round.
    private func workout(on weekday: Int, _ data: OneData) -> String? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: data.now)
        for ahead in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: ahead, to: today) else { continue }
            guard (cal.component(.weekday, from: day) + 5) % 7 == weekday else { continue }
            return data.trains(on: day) ? data.workoutName(on: day) : nil
        }
        return nil
    }

    private func change(to time: ClockTime?, on weekday: Int) {
        let before = DayMix.training(on: weekday)
        guard before != time else { return }
        DayMix.setTraining(time, on: weekday)
        changes += 1
        let name = OneWeekdayPick.name(weekday)
        toast = OneToast(time.map { "\(name) at \($0.label)" } ?? "\(name) is a rest day") {
            DayMix.setTraining(before, on: weekday)
            changes += 1
        }
    }

    private var restTimer: some View {
        OneCard {
            OneRow("Rest timer", detail: OneTrain.restLength(restSeconds) + " between sets") {
                HStack(spacing: 8) {
                    stepButton("minus", label: "Rest less", isOff: restSeconds <= 30) { restSeconds = max(restSeconds - 15, 30) }
                    stepButton("plus", label: "Rest longer", isOff: restSeconds >= 300) { restSeconds = min(restSeconds + 15, 300) }
                }
            }
        }
    }

    private func stepButton(_ symbol: String, label: String, isOff: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.daily(size: 16, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(Palette.card2, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isOff)
        .opacity(isOff ? 0.4 : 1)
        .accessibilityLabel(label)
    }
}

/// A weekday to change: 0 is Monday, like `DayMix`.
private struct OneWeekdayPick: Identifiable {
    let id: Int

    static func name(_ weekday: Int) -> String {
        // The calendar's list starts on Sunday.
        Calendar.current.standaloneWeekdaySymbols[(weekday + 1) % 7]
    }
}

/// Train on this day or not, and when.
private struct OneTrainingDaySheet: View {
    @Environment(\.dismiss) private var dismiss
    let weekday: Int
    let onSave: (ClockTime?) -> Void

    @State private var isOn: Bool
    @State private var time: Date

    init(weekday: Int, onSave: @escaping (ClockTime?) -> Void) {
        self.weekday = weekday
        self.onSave = onSave
        let mix = DayMix.load()
        // A new day starts with the time of another one.
        let minutes: Int? = mix.training(on: weekday) ?? (0..<7).compactMap { mix.training(on: $0) }.first
        let start: ClockTime = minutes.map { ClockTime(minutes: $0) } ?? MySchedule.gymStart
        _isOn = State(initialValue: true)
        _time = State(initialValue: start.on(Date()))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OneSheetHeader(OneWeekdayPick.name(weekday))
                OneCard { OneSwitch("Train on this day", isOn: $isOn) }
                if isOn {
                    DatePicker("Start time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
                Button("Save", action: save)
                    .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
    }

    private func save() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        onSave(isOn ? ClockTime(parts.hour ?? 0, parts.minute ?? 0) : nil)
        dismiss()
    }
}

#endif
