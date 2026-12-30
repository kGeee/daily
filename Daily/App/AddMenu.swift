import SwiftUI
import SwiftData

// MARK: - Logic

/// The groups on the Add page. The one that matches the tab you're on comes first.
enum AddGroup: String, CaseIterable, Identifiable {
    case plan, food, gym, journal, focus
    var id: String { rawValue }

    var title: String {
        switch self {
        case .plan: return "Plan"
        case .food: return "Food"
        case .gym: return "Train"
        case .journal: return "Journal"
        case .focus: return "Focus"
        }
    }

    var symbol: String {
        switch self {
        case .plan: return "calendar.badge.plus"
        case .food: return "fork.knife"
        case .gym: return "dumbbell.fill"
        case .journal: return "camera.fill"
        case .focus: return "timer"
        }
    }

    var color: Color {
        switch self {
        case .plan: return Palette.commute
        case .food: return Palette.food
        case .gym: return Palette.gym
        case .journal: return Palette.general
        case .focus: return Palette.focus
        }
    }

    var tint: Color {
        switch self {
        case .plan: return Palette.commuteTint
        case .food: return Palette.foodTint
        case .gym: return Palette.gymTint
        case .journal: return Palette.generalTint
        case .focus: return Palette.focusTint
        }
    }

    /// The group that belongs to a tab.
    static func matching(_ tab: AppTab) -> AddGroup {
        switch tab {
        case .today, .commute, .month, .week: return .plan
        case .food, .recipes, .restaurants: return .food
        case .gym: return .gym
        case .journal: return .journal
        case .focus: return .focus
        }
    }

    /// Every group, with the current tab's first and the rest in their usual order.
    static func ordered(for tab: AppTab) -> [AddGroup] {
        let first = matching(tab)
        return [first] + allCases.filter { $0 != first }
    }
}

extension MealSlot {
    /// The meal you're most likely logging at this time of day.
    static func suggested(at date: Date = Date(), calendar: Calendar = .current) -> MealSlot {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (c.hour ?? 12) * 60 + (c.minute ?? 0)
        switch minutes {
        case 4 * 60..<(10 * 60 + 30): return .breakfast
        case (10 * 60 + 30)..<15 * 60: return .lunch
        case (17 * 60)..<(21 * 60 + 30): return .dinner
        default: return .snack
        }
    }
}

/// Screens the Add page hands off to. They open after the Add page has closed.
enum AddDestination: Identifiable {
    case event, voice, meal(LogDraft), recipe, checkIn, journal, coach

    var id: String {
        switch self {
        case .event: return "event"
        case .voice: return "voice"
        case .meal(let draft): return "meal-\(draft.id)"
        case .recipe: return "recipe"
        case .checkIn: return "checkIn"
        case .journal: return "journal"
        case .coach: return "coach"
        }
    }
}

// MARK: - Presenting it

/// Presents the Add page (from the + in the middle of the tab bar) and whatever it opens.
/// `onSwitch` moves to another tab (after starting a workout or a focus timer).
struct AddSheetHost: ViewModifier {
    @Binding var isPresented: Bool
    let tab: AppTab
    let tabs: [AppTab]
    let onSwitch: (AppTab) -> Void

    @State private var pending: AddDestination?
    @State private var destination: AddDestination?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: {
                destination = pending
                pending = nil
            }) {
                AddSheet(tab: tab) { next in
                    pending = next
                    isPresented = false
                } onSwitch: { target in
                    isPresented = false
                    if tabs.contains(target) { onSwitch(target) }
                }
            }
            .sheet(item: $destination) { dest in
                switch dest {
                case .event: EventEditor(event: nil, defaultDay: Calendar.current.startOfDay(for: .now))
                case .voice: VoicePlanSheet(day: Calendar.current.startOfDay(for: .now))
                case .meal(let draft): LogMealSheet(draft: draft)
                case .recipe: AddRecipeSheet(recipe: nil)
                case .checkIn: CheckInSheet()
                case .journal: JournalView()
                case .coach: CoachSheet()
                }
            }
    }
}

// MARK: - The Add page

struct AddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @Query private var allSets: [SetLog]
    @Query(sort: \WaterEntry.date, order: .reverse) private var water: [WaterEntry]
    @AppStorage("pomo.label") private var focusLabel = ""
    @AppStorage(Pomodoro.Settings.focusKey, store: SharedStore.defaults) private var focusMinutes = 25

    let tab: AppTab
    let open: (AddDestination) -> Void
    let onSwitch: (AppTab) -> Void

    @State private var poured = 0

    private var slot: MealSlot { MealSlot.suggested() }
    private var activeWorkout: WorkoutSession? { sessions.first { $0.finishedAt == nil } }
    private var upNext: WorkoutTemplate? {
        let name = WorkoutTemplate.nextName(templates: templates, sessions: sessions)
        return templates.first { $0.name == name } ?? templates.first
    }
    private var waterToday: Int {
        water.prefix { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.ounces }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if AIOffer.isShown {
                    sayIt
                }
                waterCard
                ForEach(AddGroup.ordered(for: tab)) { group in
                    groupCard(group)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: poured)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                Text("Add")
                    .font(.daily(size: 32, weight: .heavy))
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.daily(size: 14, weight: .bold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 34, height: 34)
                    .background(Palette.card, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.top, 22)
    }

    // MARK: Say it (voice, first)

    /// Talk instead of tapping: "chicken soup for lunch and a 6pm call". Replaces the old floating mic.
    private var sayIt: some View {
        Button {
            open(.voice)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "mic.fill")
                    .font(.daily(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 48, height: 48)
                    .background(Palette.card, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Say it")
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.onAccent)
                    Text("\u{201C}Gym at 5:30 and a call with Sam at 7\u{201D}")
                        .font(.daily(.footnote))
                        .foregroundStyle(Palette.onAccent.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Say it: plan by voice")
    }

    // MARK: Water (logs right here)

    private var waterCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "drop.fill")
                .font(.daily(size: 16, weight: .semibold))
                .foregroundStyle(Palette.water)
                .frame(width: 40, height: 40)
                .background(Palette.waterTint, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text("Water")
                    .font(.daily(.headline))
                    .foregroundStyle(Palette.ink)
                Text("\(waterToday) oz today")
                    .font(.daily(.caption).weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .contentTransition(.numericText())
            }
            Spacer()
            ForEach([8, 16], id: \.self) { oz in
                Button {
                    withAnimation(.snappy) {
                        context.insert(WaterEntry(date: Date(), ounces: oz))
                        poured += 1
                    }
                } label: {
                    Text("+\(oz)")
                        .font(.daily(.subheadline).weight(.heavy))
                        .foregroundStyle(Palette.waterText)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Palette.waterTint, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(oz) ounces of water")
            }
        }
        .card()
    }

    // MARK: Groups

    private func groupCard(_ group: AddGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: group.symbol)
                    .font(.daily(size: 12, weight: .bold))
                    .foregroundStyle(group.color)
                SectionLabel(text: group.title, color: group.color)
                if group == AddGroup.matching(tab) {
                    Spacer()
                    Text("This tab")
                        .font(.daily(.caption2).weight(.bold))
                        .foregroundStyle(Palette.faint)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                actions(for: group)
            }
        }
        .card()
    }

    @ViewBuilder
    private func actions(for group: AddGroup) -> some View {
        switch group {
        case .plan:
            tile(group, "New event", "On today's timeline", symbol: "plus") { open(.event) }
            tile(group, "Import an invite", "Partiful, Luma, Eventbrite", symbol: "ticket.fill") { open(.event) }
        case .food:
            tile(group, "Log " + slot.title.lowercased(), "Made at home", symbol: slot.symbol) {
                open(.meal(LogDraft(slot: slot, source: .cooked)))
            }
            tile(group, "Ate out", "Restaurant or takeout", symbol: "takeoutbag.and.cup.and.straw.fill") {
                open(.meal(LogDraft(slot: slot, source: .out)))
            }
            tile(group, "New recipe", "Save one to cook", symbol: "book.closed.fill") { open(.recipe) }
        case .gym:
            if let activeWorkout {
                tile(group, "Back to workout", activeWorkout.templateName, symbol: "play.fill") { onSwitch(.gym) }
            } else {
                if let upNext {
                    tile(group, "Start " + upNext.name, "Up next", symbol: "play.fill") {
                        WorkoutStarter.start(upNext, allSets: allSets, context: context)
                        onSwitch(.gym)
                    }
                }
                if templates.count > 1 {
                    Menu {
                        ForEach(templates) { template in
                            Button(template.name) {
                                WorkoutStarter.start(template, allSets: allSets, context: context)
                                onSwitch(.gym)
                            }
                        }
                    } label: {
                        tileLabel(group, "Other workout", "Pick a template", symbol: "list.bullet")
                    }
                    .buttonStyle(.plain)
                }
            }
            if AIOffer.isShown {
                tile(group, "Ask coach", "Plan or tweak a session", symbol: "bubble.left.and.text.bubble.right.fill") {
                    open(.coach)
                }
            }
        case .journal:
            tile(group, "Check in", "Photo, clip or a note", symbol: "camera.fill") { open(.checkIn) }
            tile(group, "Journal", "See your week", symbol: "book.pages.fill") { open(.journal) }
        case .focus:
            if SharedStore.activeFocus != nil {
                tile(group, "Focus running", "Open the timer", symbol: "timer") { onSwitch(.focus) }
            } else {
                tile(group, "Start focus", "\(focusMinutes) min", symbol: "play.fill") {
                    FocusController.start(.focus, label: focusLabel, round: FocusController.nextUp.round)
                    onSwitch(.focus)
                }
            }
        }
    }

    private func tile(_ group: AddGroup, _ title: String, _ subtitle: String, symbol: String,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            tileLabel(group, title, subtitle, symbol: symbol)
        }
        .buttonStyle(.plain)
    }

    private func tileLabel(_ group: AddGroup, _ title: String, _ subtitle: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.daily(size: 15, weight: .bold))
                .foregroundStyle(Palette.onAccent)
                .frame(width: 34, height: 34)
                .background(group.color, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.daily(.subheadline).weight(.heavy))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.daily(.caption))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(group.tint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
