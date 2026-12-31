import SwiftUI

/// Every movement Daily can draw, by muscle or equipment.
struct MovesLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var group = ""
    @State private var query = ""
    @State private var open: MoveFigure?

    private var shown: [MoveFigure] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return MoveLibrary.all.filter { move in
            (group.isEmpty || move.group == group) && (text.isEmpty || move.name.localizedCaseInsensitiveContains(text))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Movements")
                        .font(.daily(size: 28, weight: .bold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.gymText)
                        .frame(minHeight: 44)
                }
                .padding(.top, 12)
                TextField("Search movements", text: $query)
                    .font(.daily(.body))
                    .padding(12)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ChoiceChip(title: "All", isOn: group.isEmpty, tint: Palette.gym) { group = "" }
                        ForEach(MoveLibrary.groups, id: \.self) { name in
                            ChoiceChip(title: name, isOn: group == name, tint: Palette.gym) { group = name }
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(shown) { move in card(move) }
                }
                if shown.isEmpty {
                    Text("No movement by that name yet. You can still add it to a workout.")
                        .font(.daily(.subheadline))
                        .foregroundStyle(Palette.muted)
                }
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .sheet(item: $open) { move in MoveDetailView(move: move) }
    }

    private func card(_ move: MoveFigure) -> some View {
        Button { open = move } label: {
            VStack(alignment: .leading, spacing: 0) {
                MoveFigureView(move: move, inset: 0.1)
                    .frame(height: 140)
                VStack(alignment: .leading, spacing: 2) {
                    Text(move.name)
                        .font(.daily(size: 15, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2, reservesSpace: true)
                    Text(move.detail)
                        .font(.daily(.caption))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// One movement, big, with its cues.
struct MoveDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let move: MoveFigure
    @State private var isSlow = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(move.name)
                            .font(.daily(size: 28, weight: .bold))
                            .foregroundStyle(Palette.ink)
                        Text(move.group == move.detail ? move.group : move.group + ", " + move.detail)
                            .font(.daily(size: 15))
                            .foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.daily(.headline))
                        .foregroundStyle(Palette.gymText)
                        .frame(minHeight: 44)
                }
                .padding(.top, 12)
                MoveFigureView(move: move, speed: isSlow ? 0.35 : 1, inset: 0.1)
                    .frame(height: 340)
                    .background(Palette.card)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                ChoiceChip(title: "Slow motion", symbol: "tortoise.fill", isOn: isSlow, tint: Palette.gym) { isSlow.toggle() }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(move.cues, id: \.self) { cue in
                        Text(OneTrain.curly(cue))
                            .font(.daily(.body))
                            .foregroundStyle(Palette.ink)
                    }
                    if let timed = move.timed {
                        Text("Counted in seconds: " + timed + ".")
                            .font(.daily(.subheadline))
                            .foregroundStyle(Palette.muted)
                    }
                    Text(move.source == "Daily" ? "Drawn from Daily’s own form guide." : "Form checked against \(move.source).")
                        .font(.daily(.footnote))
                        .foregroundStyle(Palette.muted)
                }
                .liftCard()
            }
            .padding(16)
        }
        .background(Palette.bg.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}
