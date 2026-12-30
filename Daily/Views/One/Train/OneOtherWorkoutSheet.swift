#if os(iOS)
import SwiftUI
import SwiftData

/// "Do something else": your other workouts, a few ready-made ones, cardio and the coach.
struct OneOtherWorkoutSheet: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutTemplate.order) private var templates: [WorkoutTemplate]
    @AppStorage("gym.hiddenExtras") private var hiddenExtras = ""
    /// Starts it. The template may be one that isn't saved.
    let onPick: (WorkoutTemplate) -> Void
    /// Opens another sheet once this one has closed.
    let onOpen: (OneTrainSheet) -> Void

    @State private var deleting: WorkoutTemplate?
    @State private var confirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OneSheetHeader("Do something else", detail: "Tap one to start it. Hold it to change it.")
                yours
                if !extras.isEmpty {
                    OneLabel("Ready to go")
                    ready
                }
                more
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(Palette.bg.ignoresSafeArea())
        .confirmationDialog("Delete this workout?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text("The times you’ve done it stay.")
        }
    }

    private var yours: some View {
        OneCard {
            ForEach(templates) { template in
                if template.persistentModelID != templates.first?.persistentModelID { OneDivider() }
                Button { onPick(template) } label: {
                    row(template.name, symbol: template.isCardio ? "figure.run" : "dumbbell",
                        count: template.isCardio ? "" : lifts(template.exercises.count))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Change the lifts") { onOpen(.edit(template)) }
                    Button("Delete", role: .destructive) {
                        deleting = template
                        confirm = true
                    }
                }
            }
        }
    }

    private var ready: some View {
        OneCard {
            ForEach(extras, id: \.name) { extra in
                if extra.name != extras.first?.name { OneDivider() }
                Button { onPick(WorkoutTemplate(name: extra.name, order: 0, exercises: extra.exercises)) } label: {
                    row(extra.name, symbol: "dumbbell", count: lifts(extra.exercises.count))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Add to your workouts") { add(extra.name, extra.exercises) }
                    Button("Hide this") { hiddenExtras += (hiddenExtras.isEmpty ? "" : ",") + extra.name }
                }
            }
        }
    }

    private var more: some View {
        OneCard {
            Button { onOpen(.new) } label: {
                OneRow("New workout", detail: "Your own list of lifts", symbol: "plus")
            }
            .buttonStyle(.plain)
            if Keychain.hasKey {
                OneDivider()
                Button { onOpen(.coach) } label: {
                    OneRow("Ask the coach", detail: "Say what you have time for", symbol: "bubble.left")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ name: String, symbol: String, count: String) -> some View {
        OneRow(name, lead: { OneIcon(symbol) }, trail: {
            Text(count).font(.daily(size: 15)).foregroundStyle(Palette.muted)
        })
    }

    private func lifts(_ count: Int) -> String { count == 1 ? "1 lift" : "\(count) lifts" }

    /// Kettlebell and bodyweight, until you've added or hidden them.
    private var extras: [(name: String, exercises: [String])] {
        let hidden = Set(hiddenExtras.split(separator: ",").map(String.init))
        return WorkoutTemplate.extras.filter { extra in
            !hidden.contains(extra.name) && !templates.contains { $0.name == extra.name }
        }
    }

    private func add(_ name: String, _ exercises: [String]) {
        let order = (templates.map(\.order).max() ?? -1) + 1
        context.insert(WorkoutTemplate(name: name, order: order, exercises: exercises))
    }

    private func delete() {
        guard let gone = deleting else { return }
        deleting = nil
        context.delete(gone)
    }
}

#endif
