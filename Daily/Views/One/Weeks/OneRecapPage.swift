#if os(iOS)
import SwiftUI
import SwiftData

/// A month in numbers.
struct OneRecapPage: View {
    /// Any day in the month.
    let month: Date

    /// Average night, once Apple Health has answered.
    @State private var sleep: TimeInterval?

    init(month: Date) {
        self.month = month
    }

    var body: some View {
        OneScope { data in
            OneRecapBody(recap: recap(data), sleep: sleep)
        }
        .task(id: month) { await loadSleep() }
    }

    private func recap(_ data: OneData) -> OneRecap {
        let finished: [Date] = data.sessions.filter { $0.finishedAt != nil }.map(\.date)
        return OneRecap.make(month: month, now: data.now, workouts: finished, food: data.food,
                             sets: LiftProgress.sets(from: data.sets))
    }

    /// One night at a time, so the page is there long before this is.
    private func loadSleep() async {
        guard Health.isEnabled else { return }
        let nights: [Date] = MonthGrid.cells(for: month).compactMap { $0 }.filter { $0 <= Date() }
        var slept: [TimeInterval] = []
        for night in nights {
            if Task.isCancelled { return }
            if let time = await Health.sleep(endingOn: night) { slept.append(time) }
        }
        guard !slept.isEmpty else { return }
        let total: TimeInterval = slept.reduce(0, +)
        withAnimation(.snappy) { sleep = total / Double(slept.count) }
    }
}

private struct OneRecapBody: View {
    let recap: OneRecap
    let sleep: TimeInterval?

    @State private var card: Image?

    init(recap: OneRecap, sleep: TimeInterval?) {
        self.recap = recap
        self.sleep = sleep
    }

    private struct Tile: Identifiable {
        var value: String
        var label: String
        var id: String { label }
    }

    private var isEmpty: Bool { recap.isEmpty && sleep == nil }

    var body: some View {
        OnePage(recap.name) {
            if isEmpty {
                empty
            } else {
                if recap.trained > 0 { hero }
                if !tiles.isEmpty { tileGrid }
                if !recap.dishes.isEmpty { mostEaten }
            }
        } action: {
            if !recap.isEmpty { share }
        }
        .task(id: recap.text) { card = ShareCard.render(OneRecapCard(recap: recap)) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("A quiet month")
                .font(.daily(size: 28, weight: .bold))
                .foregroundStyle(Palette.ink)
            OneNote("Nothing was saved in \(recap.name). Log a meal or finish a workout, and the month adds itself up here.")
        }
        .padding(.top, 20)
    }

    private var hero: some View {
        OneHeroCard(fill: Palette.spotFood) {
            Text("You trained").font(.daily(size: 17))
            Text(recap.trainedText)
                .font(.daily(size: 64, weight: .bold))
                .tracking(-2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let line = recap.comparison() {
                Text(line).font(.daily(size: 17)).opacity(0.92)
            }
        }
    }

    // MARK: Tiles

    private var tiles: [Tile] {
        var tiles: [Tile] = []
        if let protein = recap.protein { tiles.append(Tile(value: "\(protein) g", label: "protein a day")) }
        if recap.homeDinners > 0 {
            tiles.append(Tile(value: "\(recap.homeDinners)", label: recap.homeDinners == 1 ? "dinner at home" : "dinners at home"))
        }
        if let lift = recap.lift {
            tiles.append(Tile(value: "+" + Coach.format(lift.gain) + " lb", label: "on your " + lift.exercise.lowercased()))
        }
        if let sleep { tiles.append(Tile(value: OneRecap.sleepText(sleep), label: "of sleep a night")) }
        return tiles
    }

    private var tileGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)]
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(tiles) { tile in tileView(tile) }
        }
    }

    private func tileView(_ tile: Tile) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(tile.value)
                .font(.daily(size: 26, weight: .bold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(tile.label)
                .font(.daily(size: 14))
                .foregroundStyle(Palette.muted)
                .lineLimit(2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Food

    private var mostEaten: some View {
        VStack(alignment: .leading, spacing: 10) {
            OneTitle("What you ate most")
            HStack(alignment: .top, spacing: 12) {
                ForEach(recap.dishes) { dish in
                    VStack(spacing: 3) {
                        OneDish(name: dish.name, size: 92)
                        Text(dish.name)
                            .font(.daily(size: 15, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                        Text("\(dish.times) times").font(.daily(size: 14)).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Share

    /// The picture once it's drawn; the same numbers as text until then.
    @ViewBuilder
    private var share: some View {
        let title = "Share " + recap.name
        if let card {
            ShareLink(item: card, preview: SharePreview("My " + recap.name, image: card)) { Text(title) }
                .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
        } else {
            ShareLink(item: recap.text) { Text(title) }
                .buttonStyle(SpotButtonStyle(fill: Palette.ink, ink: Palette.bg))
        }
    }
}

/// The month as a story-sized picture. Sleep stays out: Health data isn't for sharing.
private struct OneRecapCard: View {
    let recap: OneRecap

    init(recap: OneRecap) {
        self.recap = recap
    }

    /// The dishes are drawn, so their line isn't needed as well.
    private var lines: [String] {
        var copy = recap
        copy.dishes = []
        return copy.lines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("My " + recap.name)
                .font(.daily(size: 44, weight: .bold))
                .tracking(-1.4)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            ForEach(lines, id: \.self) { line in
                Text(line).font(.daily(size: 23, weight: .bold)).lineLimit(2)
            }
            Spacer(minLength: 0)
            if !recap.dishes.isEmpty {
                Text("What I ate most").font(.daily(size: 17, weight: .bold))
                HStack(spacing: 12) {
                    ForEach(recap.dishes) { dish in OneDish(name: dish.name, size: 92) }
                }
            }
            Text("Made with Daily").font(.daily(size: 13, weight: .bold)).opacity(0.8).padding(.top, 10)
        }
        .foregroundStyle(Palette.heroOn)
        .padding(28)
        .frame(width: ShareCard.size.width, height: ShareCard.size.height, alignment: .topLeading)
        .background(Palette.spotFood)
    }
}
#endif
