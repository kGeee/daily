#if os(iOS)
import SwiftUI
import SwiftData

/// "‹ Last week    Next week ›" over the week and the month. The middle leads back to now.
struct OnePager: View {
    let back: String
    let forward: String
    /// Shown once you're more than one step away.
    var home: String?
    var canGoBack: Bool
    var canGoForward: Bool
    /// -1 or 1, or 0 for back to now.
    let onMove: (Int) -> Void

    init(back: String, forward: String, home: String?, canGoBack: Bool = true, canGoForward: Bool = true,
         onMove: @escaping (Int) -> Void) {
        self.back = back
        self.forward = forward
        self.home = home
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.onMove = onMove
    }

    var body: some View {
        HStack(spacing: 8) {
            if canGoBack {
                Button { onMove(-1) } label: {
                    HStack(spacing: 6) {
                        arrow("chevron.left")
                        label(back)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
            Spacer(minLength: 0)
            if let home {
                Button { onMove(0) } label: {
                    label(home).frame(minHeight: 44).contentShape(Rectangle())
                }
                Spacer(minLength: 0)
            }
            if canGoForward {
                Button { onMove(1) } label: {
                    HStack(spacing: 6) {
                        label(forward)
                        arrow("chevron.right")
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.muted)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.daily(size: 15, weight: .bold)).lineLimit(1)
    }

    private func arrow(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.daily(size: 13, weight: .bold)).accessibilityHidden(true)
    }
}

/// Type what you'll eat on a day ahead, when it isn't one of your recipes.
struct OneNameMealSheet: View {
    let slot: MealSlot
    let day: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var plans: [MealPlan]
    @State private var name = ""
    @FocusState private var focused: Bool

    init(slot: MealSlot, day: Date) {
        self.slot = slot
        self.day = day
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            OneSheetHeader(slot.title, detail: day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            TextField("What are you having?", text: $name)
                .font(.daily(size: 17, weight: .bold))
                .foregroundStyle(Palette.ink)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(save)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button("Save", action: save)
                .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
                .disabled(trimmed.isEmpty)
                .opacity(trimmed.isEmpty ? 0.5 : 1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .background(Palette.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        let key = DayKey.of(day)
        if let plan = plans.first(where: { $0.dayKey == key && $0.slot == slot }) {
            plan.title = trimmed
        } else {
            context.insert(MealPlan(dayKey: key, slot: slot, title: trimmed))
        }
        dismiss()
    }
}
#endif
