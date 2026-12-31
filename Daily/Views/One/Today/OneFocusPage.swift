#if os(iOS)
import SwiftUI
import SwiftData

/// A quiet timer for a work block.
struct OneFocusPage: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FocusSession.start, order: .reverse) private var sessions: [FocusSession]
    @AppStorage("pomo.label") private var label = ""

    @State private var now = Date()
    @State private var active: Pomodoro.Active? = SharedStore.activeFocus
    @State private var nextUp = FocusController.nextUp
    @State private var changingLength = false
    @FocusState private var labelFocused: Bool

    private var phase: Pomodoro.Phase { active?.phase ?? nextUp.phase }
    private var round: Int { active?.round ?? nextUp.round }

    private var remaining: TimeInterval {
        if let active { return Pomodoro.remaining(active, at: now) }
        return TimeInterval(Pomodoro.Settings.load().minutes(for: phase) * 60)
    }

    var body: some View {
        OneScope { data in page(data) }
            .task {
                // Tick once a second; log the round when the timer runs out.
                while !Task.isCancelled {
                    tick()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            .sheet(isPresented: $changingLength, onDismiss: { now = Date() }) { OneFocusLengthSheet() }
    }

    private func tick() {
        let time = Date()
        if FocusController.settle(context: context, at: time) { nextUp = FocusController.nextUp }
        let running = SharedStore.activeFocus
        // With no timer there's nothing to count, so the page isn't redrawn every second.
        if running != nil || active != nil { now = time }
        if active != running { active = running }
    }

    private func page(_ data: OneData) -> some View {
        let items = data.items(on: data.now)
        let next = items.first { !$0.done && $0.kind != .quiet && OneDayList.begins($0) > data.now }
        return OnePage(phase.title, fill: Palette.spotQuiet) {
            DaySlices(now: OneDayList.slice(items, at: data.now), symbol: phase.symbol, fill: Palette.spotQuiet)
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .padding(.top, 8)
            timer
            Text(OneDayList.focusNote(phase: phase, round: round, settings: .load(), next: next))
                .font(.daily(size: 17))
                .opacity(0.92)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            topic
            todayLine
        } action: {
            VStack(spacing: 2) {
                mainButton
                quietButtons
            }
        }
    }

    // MARK: The timer

    private var timer: some View {
        VStack(spacing: 2) {
            Text(Pomodoro.clock(remaining))
                .font(.daily(size: 76, weight: .bold).monospacedDigit())
                .tracking(-2)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if active?.isPaused == true { Text("Paused").font(.daily(size: 17, weight: .bold)) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// What you're working on: a field until you start, then just the words.
    @ViewBuilder
    private var topic: some View {
        if phase == .focus {
            if let active {
                if !active.label.isEmpty {
                    Text(active.label).font(.daily(size: 17, weight: .bold)).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            } else {
                TextField("", text: $label,
                          prompt: Text("What are you working on?").foregroundStyle(Palette.heroOn.opacity(0.7)))
                    .font(.daily(size: 17, weight: .bold))
                    .multilineTextAlignment(.center)
                    .focused($labelFocused)
                    .submitLabel(.done)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 50)
                    .background(Palette.heroOn.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityLabel("What are you working on?")
            }
        }
    }

    @ViewBuilder
    private var todayLine: some View {
        let rounds = FocusStats.rounds(on: now, in: sessions)
        let minutes = FocusStats.minutes(on: now, in: sessions)
        if minutes > 0 {
            Text(todayWords(rounds: rounds, minutes: minutes))
                .font(.daily(size: 15))
                .opacity(0.85)
                .frame(maxWidth: .infinity)
        }
    }

    private func todayWords(rounds: Int, minutes: Int) -> String {
        let time = OneDayList.length(minutes)
        switch rounds {
        case 0: return "\(time) of focus today"
        case 1: return "1 round today, \(time)"
        default: return "\(rounds) rounds today, \(time)"
        }
    }

    // MARK: Buttons

    @ViewBuilder
    private var mainButton: some View {
        if let active {
            Button(active.isPaused ? "Resume" : "Pause") {
                if active.isPaused { FocusController.resume() } else { FocusController.pause() }
                tick()
            }
            .buttonStyle(SpotButtonStyle())
        } else {
            Button(phase == .focus ? "Start" : "Start the break") {
                labelFocused = false
                FocusController.start(phase, label: phase == .focus ? label : "", round: round)
                tick()
            }
            .buttonStyle(SpotButtonStyle())
        }
    }

    private var quietButtons: some View {
        HStack(spacing: 4) {
            if let active {
                OneQuietButton("Add 5 min") { addFive() }
                OneQuietButton(active.phase == .focus ? "End" : "Skip the break") {
                    if active.phase == .focus {
                        FocusController.stop(context: context)
                    } else {
                        FocusController.skip(context: context)
                    }
                    nextUp = FocusController.nextUp
                    tick()
                }
            } else {
                OneQuietButton("Change length") { changingLength = true }
                if phase != .focus {
                    OneQuietButton("Skip the break") {
                        FocusController.skip(context: context)
                        nextUp = FocusController.nextUp
                    }
                } else if round > 1 {
                    OneQuietButton("Back to round 1") {
                        FocusController.setNextUp(.focus, round: 1)
                        nextUp = FocusController.nextUp
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Pausing and resuming around the change moves the "time's up" notification too.
    private func addFive() {
        guard let running = SharedStore.activeFocus else { return }
        if !running.isPaused { FocusController.pause() }
        if let held = SharedStore.activeFocus { SharedStore.activeFocus = OneDayList.longer(held, by: 5 * 60) }
        if !running.isPaused { FocusController.resume() }
        tick()
    }
}

/// How long you focus and rest. Applies to the next timer.
private struct OneFocusLengthSheet: View {
    @AppStorage(Pomodoro.Settings.focusKey, store: SharedStore.defaults) private var focusMinutes = 25
    @AppStorage(Pomodoro.Settings.shortKey, store: SharedStore.defaults) private var shortMinutes = 5
    @AppStorage(Pomodoro.Settings.longKey, store: SharedStore.defaults) private var longMinutes = 15
    @AppStorage(Pomodoro.Settings.roundsKey, store: SharedStore.defaults) private var roundsPerSet = 4

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OneSheetHeader("How long?")
                HStack(spacing: 8) {
                    ForEach([15, 25, 45, 60], id: \.self) { minutes in
                        OneChip("\(minutes) min", isOn: focusMinutes == minutes) { focusMinutes = minutes }
                    }
                }
                OneCard {
                    stepper("Focus", value: $focusMinutes, in: 5...120, step: 5, unit: "min")
                    OneDivider()
                    stepper("Break", value: $shortMinutes, in: 1...30, step: 1, unit: "min")
                    OneDivider()
                    stepper("Long break", value: $longMinutes, in: 5...60, step: 5, unit: "min")
                    OneDivider()
                    stepper("Long break after", value: $roundsPerSet, in: 2...8, step: 1, unit: "rounds")
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func stepper(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title).font(.daily(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                Spacer(minLength: 6)
                Text("\(value.wrappedValue) \(unit)").font(.daily(size: 15)).foregroundStyle(Palette.muted)
            }
        }
        .frame(minHeight: 58)
    }
}
#endif
