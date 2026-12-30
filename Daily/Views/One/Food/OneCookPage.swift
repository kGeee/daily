#if os(iOS)
import SwiftUI
import SwiftData
import AVFoundation
import UserNotifications

/// Cooking, one step at a time. The screen stays on and the bar at the bottom is hidden.
struct OneCookPage: View {
    let recipe: Recipe

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var index = 0
    @State private var reading = false
    @State private var helper = OneCookHelper()
    @State private var ending: Ending?
    @State private var leftovers: LeftoversDraft?

    /// After the last step.
    private struct Ending {
        /// Puts the kitchen back as it was, if cooking changed anything.
        var putBack: (() -> Void)?
        /// Today's meal this was for, until you've logged it.
        var slot: MealSlot?
        /// Takes back "Ate it".
        var undoAte: (() -> Void)?
    }

    private var steps: [OneFood.Step] { recipe.steps.map(OneFood.step) }

    var body: some View {
        OneScope { data in page(data) }
            .foregroundStyle(Palette.heroOn)
            .environment(\.oneOnFill, true)
            .background(Palette.spotFood.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbarBackground(Palette.spotFood, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.daily(size: 16, weight: .bold))
                            .foregroundStyle(Palette.heroOn)
                            .frame(width: 40, height: 40)
                            .background(Palette.heroOn.opacity(0.16), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
            }
            .oneBar(.hidden)
            .onAppear { Platform.keepScreenOn(true) }
            .onDisappear {
                Platform.keepScreenOn(false)
                helper.stopReading()
            }
            .onChange(of: index) { _, new in
                if reading { read(new) }
            }
            .sheet(item: $leftovers, onDismiss: { dismiss() }) { draft in
                LeftoversSheet(draft: draft, day: Date()).presentationDetents([.medium, .large])
            }
    }

    private var title: String {
        ending == nil && !steps.isEmpty ? "Step \(index + 1) of \(steps.count)" : ""
    }

    private func page(_ data: OneData) -> some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 12)
                    DishPicture(name: recipe.name)
                        .frame(maxWidth: .infinity)
                        .frame(height: min(max(geo.size.height * 0.3, 140), 210))
                    Spacer(minLength: 16)
                    if let ending {
                        endPage(ending, data)
                    } else if steps.indices.contains(index) {
                        stepPage(steps[index], data)
                    } else {
                        noSteps
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    // MARK: A step

    @ViewBuilder
    private func stepPage(_ step: OneFood.Step, _ data: OneData) -> some View {
        words(step.title, size: CGFloat(OneFood.wordSize(step.title)))
        if !step.detail.isEmpty {
            Text(step.detail)
                .font(.daily(size: 21))
                .opacity(0.94)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        amounts
        timers
        Button(isLast ? lastLabel : "Next step") {
            if isLast { finish(data) } else { move(1) }
        }
        .buttonStyle(SpotButtonStyle())
        .padding(.top, 14)
        HStack(spacing: 4) {
            if index > 0 { OneQuietButton("Back") { move(-1) } }
            OneQuietButton(reading ? "Stop reading" : "Read aloud") {
                reading.toggle()
                if reading { read(index) } else { helper.stopReading() }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private var isLast: Bool { index >= steps.count - 1 }

    private var lastLabel: String { recipe.slot == .dinner ? "Dinner’s ready" : "It’s ready" }

    private func move(_ by: Int) {
        withAnimation(.snappy) { index = min(max(index + by, 0), max(steps.count - 1, 0)) }
    }

    private func words(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.daily(size: size, weight: .bold))
            .tracking(size > 30 ? -1.4 : -0.4)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    /// The amounts of what this step names, so you don't have to go back for them.
    @ViewBuilder
    private var amounts: some View {
        let lines = OneFood.mentioned(in: recipe.steps[index], ingredients: recipe.ingredients)
        if !lines.isEmpty {
            Text(lines.joined(separator: ", "))
                .font(.daily(size: 15, weight: .bold))
                .opacity(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    private func read(_ number: Int) {
        guard recipe.steps.indices.contains(number) else { return }
        helper.say("Step \(number + 1). " + recipe.steps[number])
    }

    // MARK: Timers

    /// One line per time this step names, then the timers still going from earlier steps.
    private var timers: some View {
        let found = CookTimer.durations(in: recipe.steps[index])
        return TimelineView(.periodic(from: .now, by: 1)) { tick in
            VStack(spacing: 8) {
                ForEach(found, id: \.self) { seconds in
                    if let timer = helper.timer(step: index, seconds: seconds) {
                        running(timer, now: tick.date)
                    } else {
                        waiting(seconds)
                    }
                }
                ForEach(helper.timers.filter { $0.step != index }) { timer in
                    running(timer, now: tick.date)
                }
            }
        }
        .padding(.top, 14)
    }

    private func waiting(_ seconds: Int) -> some View {
        Button {
            helper.start(seconds: seconds, step: index, recipe: recipe.name, text: recipe.steps[index])
        } label: {
            timerRow(OneFood.clock(seconds), detail: nil, action: "Start the timer")
        }
        .buttonStyle(.plain)
    }

    private func running(_ timer: OneCookHelper.Timer, now: Date) -> some View {
        let left = Int(timer.end.timeIntervalSince(now).rounded(.up))
        let done = left <= 0
        return Button { helper.stop(timer) } label: {
            timerRow(done ? "Done" : OneFood.clock(left),
                     detail: timer.step == index ? nil : "Step \(timer.step + 1)", action: done ? "OK" : "Stop")
        }
        .buttonStyle(.plain)
    }

    private func timerRow(_ time: String, detail: String?, action: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "timer").font(.daily(size: 22, weight: .semibold))
            Text(time).font(.daily(size: 26, weight: .bold).monospacedDigit())
            if let detail { Text(detail).font(.daily(size: 15)).opacity(0.85) }
            Spacer(minLength: 4)
            Text(action).font(.daily(size: 15, weight: .bold))
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 62)
        .background(Palette.scrim.opacity(0.18), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: The end

    /// Takes the ingredients down a step in the kitchen, then offers to log the meal if it's the next one today.
    private func finish(_ data: OneData) {
        helper.stopAll()
        reading = false
        // Only offer the way back when something in the kitchen really changed.
        let fullBefore: Int = data.stock.filter { $0.level == .plenty }.count
        let undo = PantryMatch.cooked(recipe, stock: data.stock, context: context)
        let fullAfter: Int = data.stock.filter { $0.level == .plenty }.count
        let took = fullAfter < fullBefore
        let next = OneFood.next(data.items(on: data.now), at: data.now)
        var slot: MealSlot?
        if let next, next.title == recipe.name { slot = OneThing.mealSlot(of: next.id) }
        if slot == nil, !took {
            dismiss()
        } else {
            withAnimation(.snappy) { ending = Ending(putBack: took ? undo : nil, slot: slot, undoAte: nil) }
        }
    }

    @ViewBuilder
    private func endPage(_ end: Ending, _ data: OneData) -> some View {
        words(end.undoAte == nil ? lastLabel : "Logged", size: 46)
        Text(endLine(end, data))
            .font(.daily(size: 19))
            .opacity(0.94)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
            .padding(.bottom, 16)
        if let slot = end.slot {
            Button("Ate it") { eat(slot, data) }.buttonStyle(SpotButtonStyle())
        } else {
            Button("Done") { dismiss() }.buttonStyle(SpotButtonStyle())
        }
        HStack(spacing: 4) {
            if end.slot != nil { OneQuietButton("Not yet") { dismiss() } }
            if let undoAte = end.undoAte {
                OneQuietButton("Undo") {
                    undoAte()
                    dismiss()
                }
            }
            if let putBack = end.putBack {
                OneQuietButton("Put it back") {
                    putBack()
                    ending?.putBack = nil
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func endLine(_ end: Ending, _ data: OneData) -> String {
        var text = recipe.name + "."
        if let protein = OneFood.mealProtein(recipe) { text += " \(protein) g of protein." }
        if end.putBack != nil { text += " What you used now shows as some left in your kitchen." }
        return text
    }

    private func eat(_ slot: MealSlot, _ data: OneData) {
        switch MealLog.eat(slot, on: data.now, data: data, context: context) {
        case .logged(_, let undo):
            withAnimation(.snappy) {
                ending?.slot = nil
                ending?.undoAte = undo
            }
        case .leftovers(let draft): leftovers = draft
        case .eatingOut, .nothingPlanned: dismiss()
        }
    }

    /// Only if the last step was deleted while this page was open.
    private var noSteps: some View {
        VStack(alignment: .leading, spacing: 14) {
            words("No steps yet", size: 46)
            OneNote("Go back and add them with the pencil, one per line.")
            Button("Go back") { dismiss() }.buttonStyle(SpotButtonStyle())
        }
    }
}

/// Reading aloud and the timers. A class, so a timer keeps counting while the page moves on.
@Observable
final class OneCookHelper {
    struct Timer: Identifiable {
        let id = UUID()
        var step: Int
        var seconds: Int
        var end: Date
        var notice: String { "cook-" + id.uuidString }
    }

    private(set) var timers: [Timer] = []
    /// Made on first use: SwiftUI may create this class more often than it keeps it.
    @ObservationIgnored private lazy var voice = AVSpeechSynthesizer()

    func timer(step: Int, seconds: Int) -> Timer? {
        timers.first { $0.step == step && $0.seconds == seconds }
    }

    func start(seconds: Int, step: Int, recipe: String, text: String) {
        let timer = Timer(step: step, seconds: seconds, end: Date().addingTimeInterval(TimeInterval(seconds)))
        timers.append(timer)

        let content = UNMutableNotificationContent()
        content.title = "Timer done: " + recipe
        content.body = "Step \(step + 1). " + text
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: timer.notice, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false))
        Task {
            _ = await Reminders.requestPermission()
            try? await UNUserNotificationCenter.current().add(request)
        }
        // A notification makes no sound while Daily is open, so say it.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            let late = Date().timeIntervalSince(timer.end)
            if late < 5, self.timers.contains(where: { $0.id == timer.id }) { self.say("The timer for step \(step + 1) is done.") }
        }
    }

    func stop(_ timer: Timer) {
        timers.removeAll { $0.id == timer.id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [timer.notice])
    }

    func stopAll() {
        for timer in timers { stop(timer) }
        stopReading()
    }

    func say(_ text: String) {
        // Heard with the ringer off too, on top of any music.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: .mixWithOthers)
        voice.stopSpeaking(at: .immediate)
        voice.speak(AVSpeechUtterance(string: text))
    }

    func stopReading() { voice.stopSpeaking(at: .immediate) }
}
#endif
