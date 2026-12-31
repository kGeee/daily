#if os(iOS)
import SwiftUI
import SwiftData

/// Your places and your scores; picking one logs the meal.
struct OneEatingOutPage: View {
    var slot: MealSlot? = nil

    @Environment(\.modelContext) private var context
    @Query(sort: \Restaurant.createdAt) private var restaurants: [Restaurant]
    @Query(sort: \FoodEntry.date, order: .reverse) private var food: [FoodEntry]
    @State private var query = ""
    @State private var draft: LogDraft?
    @State private var viewing: Restaurant?
    @State private var finding = false
    /// A place just found on the map; its log opens once the search has closed.
    @State private var found: Restaurant?
    @State private var countBefore = 0
    @State private var toast: OneToast?

    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let visits = OneFood.visits(in: food)
        let scores = RestaurantRanking.scores(restaurants)
        let shown = OneFood.places(restaurants, visits: visits).filter { place in
            RecipeSearch.matches(typed, fields: [place.name, place.cuisine, place.address])
        }

        OnePage("Eating out") {
            OneFoodSearchField(prompt: "Search or add a place", text: $query)
            if !shown.isEmpty {
                list(shown, visits: visits, scores: scores)
                OneNote("Scores are yours, out of 10. Tap a place to log a meal there, or its score to see more.")
                    .padding(.horizontal, 4)
            } else if restaurants.isEmpty, typed.isEmpty {
                OneNote("Nothing saved yet. Add a place after you eat there, score it, and your own list builds up here.")
                    .padding(.horizontal, 4)
            }
            adding
        }
        .oneToast($toast)
        .sheet(item: $draft, onDismiss: {
            if loggedCount() > countBefore { toast = OneToast("Logged") }
        }) { draft in
            LogMealSheet(draft: draft)
        }
        .sheet(item: $viewing) { place in RestaurantDetailSheet(restaurant: place) }
        .sheet(isPresented: $finding, onDismiss: {
            guard let place = found else { return }
            found = nil
            query = ""
            log(place)
        }) {
            RestaurantSearchSheet(title: "Where did you eat?") { result in
                found = RestaurantStore.findOrCreate(result, in: restaurants, context: context)
            }
        }
    }

    // MARK: Your places

    private func list(_ places: [Restaurant], visits: [UUID: [Date]], scores: [UUID: Double]) -> some View {
        OneCard {
            ForEach(places) { place in
                if place.id != places.first?.id { OneDivider() }
                row(place, visits: visits[place.id] ?? [], score: scores[place.id])
            }
        }
    }

    private func row(_ place: Restaurant, visits: [Date], score: Double?) -> some View {
        HStack(spacing: 0) {
            Button { log(place) } label: {
                OneRow(place.name, detail: OneFood.visitLine(visits, wantToTry: place.wantToTry, now: Date())) {
                    OneIcon("mappin.and.ellipse")
                } trail: {
                    EmptyView()
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Logs a meal here")
            Button { viewing = place } label: {
                Group {
                    if let score {
                        Text(String(format: "%.1f", score)).font(.daily(size: 20, weight: .bold).monospacedDigit())
                    } else {
                        OneChevron()
                    }
                }
                .foregroundStyle(Palette.ink)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(aboutLabel(place, score: score))
        }
    }

    private func aboutLabel(_ place: Restaurant, score: Double?) -> String {
        guard let score else { return "About \(place.name)" }
        let number = String(format: "%.1f", score)
        return "Your score \(number). About \(place.name)"
    }

    // MARK: Adding one

    private var adding: some View {
        OneCard {
            if !typed.isEmpty {
                Button { addTyped() } label: {
                    OneRow("Add “\(typed)”", detail: "Just the name", symbol: "plus")
                }
                OneDivider()
            }
            Button { finding = true } label: {
                OneRow("Find a place", detail: "Adds the address and a map", symbol: "magnifyingglass")
            }
        }
        .buttonStyle(.plain)
    }

    private func addTyped() {
        let place = RestaurantStore.findOrCreate(PlaceResult(name: typed), in: restaurants, context: context)
        query = ""
        log(place)
    }

    private func log(_ place: Restaurant) {
        countBefore = loggedCount()
        draft = LogDraft(slot: slot ?? MealSlot.suggested(), source: .out, name: place.name, restaurantID: place.id)
    }

    private func loggedCount() -> Int { (try? context.fetchCount(FetchDescriptor<FoodEntry>())) ?? 0 }
}
#endif
