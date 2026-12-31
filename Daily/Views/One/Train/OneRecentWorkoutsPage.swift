#if os(iOS)
import SwiftUI
import SwiftData

/// Every finished workout, newest first. Tapping one opens its sets in place.
@MainActor
struct OneRecentWorkoutsPage: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.date, order: .reverse) private var sessions: [WorkoutSession]
    @State private var open: Date?
    @State private var deleting: WorkoutSession?
    @State private var confirm = false

    var body: some View {
        let finished = Array(sessions.filter { $0.finishedAt != nil }.prefix(60))
        OnePage("Recent workouts") {
            if finished.isEmpty {
                OneNote("Finished workouts show up here.")
            } else {
                OneCard {
                    ForEach(finished) { session in
                        if session.persistentModelID != finished.first?.persistentModelID { OneDivider() }
                        row(session)
                        if open == session.date { details(session) }
                    }
                }
            }
        }
        .animation(.snappy, value: open)
        .confirmationDialog("Delete this workout?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text("Its sets leave your progress too.")
        }
    }

    private func row(_ session: WorkoutSession) -> some View {
        let count = session.allSets.filter { $0.isDone && !$0.isWarmup }.count
        let day = session.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let length = OneTrain.inSentence(OneTrain.length(minutes: session.activeMinutes))
        let detail = count > 0 ? "\(day), \(length), \(OneTrain.sets(count))" : "\(day), \(length)"
        return Button { open = open == session.date ? nil : session.date } label: {
            OneRow(session.templateName, detail: detail) {
                Text("\(Burn.calories(for: session)) cal").font(.daily(size: 15)).foregroundStyle(Palette.muted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(open == session.date ? "Hides the sets" : "Shows the sets")
    }

    private func details(_ session: WorkoutSession) -> some View {
        let lifts = OneWorkoutDonePage.lifts(of: session)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(lifts, id: \.name) { lift in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(lift.name).font(.daily(size: 15))
                    Spacer(minLength: 4)
                    Text(lift.sets).font(.daily(size: 15, weight: .bold)).multilineTextAlignment(.trailing)
                }
            }
            if let cardio = OneTrain.cardio(minutes: session.cardioMinutes, kindRaw: session.cardioKindRaw) {
                Text(cardio).font(.daily(size: 15))
            }
            Button("Delete") {
                deleting = session
                confirm = true
            }
            .buttonStyle(SpotPillStyle(fill: Palette.card2, ink: Palette.danger))
            .padding(.top, 4)
        }
        .padding(.bottom, 12)
    }

    private func delete() {
        guard let gone = deleting else { return }
        deleting = nil
        open = nil
        context.delete(gone)
    }
}

#endif
