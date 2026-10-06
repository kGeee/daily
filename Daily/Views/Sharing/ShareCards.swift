import SwiftUI

/// Story-sized (9:16) cards for sharing to Instagram Stories, Messages and so on.
/// They're drawn at 360×640 points and rendered at 3× (1080×1920 pixels).
enum ShareCard {
    static let size = CGSize(width: 360, height: 640)

    /// Renders a card to an image the share sheet can send.
    @MainActor
    static func render<V: View>(_ view: V) -> Image? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 3
        guard let cg = renderer.cgImage else { return nil }
        return Image(decorative: cg, scale: 3)
    }

    /// The first few ingredients, shortened for the card.
    static func ingredientPreview(_ ingredients: [String], limit: Int = 7) -> [String] {
        let shown = ingredients.prefix(limit).map { $0.count > 34 ? String($0.prefix(33)) + "…" : $0 }
        let more = ingredients.count - shown.count
        return more > 0 ? shown + ["+ \(more) more"] : shown
    }
}

/// The little "Daily" mark at the bottom of every card.
private struct CardFooter: View {
    var color: Color = Palette.heroOn

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.fill")
                .font(.system(size: 11, weight: .bold))
            Text("Made with Daily")
                .font(.system(size: 12, weight: .bold))
        }
        .foregroundStyle(color.opacity(0.8))
    }
}

/// A recipe: name, your score, what it makes, ingredients and macros.
struct RecipeShareCard: View {
    let name: String
    let makes: String
    let ingredients: [String]
    let macros: String?
    let score: Double?
    let feeling: RestaurantFeeling?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.heroFood, Palette.food], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("RECIPE")
                        .font(.system(size: 12, weight: .heavy))
                        .tracking(1.5)
                        .foregroundStyle(Palette.heroOn.opacity(0.8))
                    Spacer()
                    if let score {
                        Text(String(format: "%.1f", score))
                            .font(.system(size: 22, weight: .heavy))
                            .foregroundStyle(feeling?.color ?? Palette.food)
                            .frame(width: 64, height: 64)
                            .background(Palette.heroOn, in: Circle())
                    }
                }
                Text(name)
                    .font(.system(size: 34, weight: .heavy))
                    .foregroundStyle(Palette.heroOn)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                Text(makes)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.heroOn.opacity(0.85))
                    .lineLimit(2)
                if !ingredients.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("INGREDIENTS")
                            .font(.system(size: 11, weight: .heavy))
                            .tracking(1.2)
                            .foregroundStyle(Palette.heroOn.opacity(0.7))
                        ForEach(ShareCard.ingredientPreview(ingredients), id: \.self) { line in
                            Text("• " + line)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Palette.heroOn)
                                .lineLimit(1)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.scrim.opacity(0.18), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                Spacer(minLength: 0)
                if let macros {
                    Label(macros, systemImage: "flame.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.heroOn)
                }
                CardFooter()
            }
            .padding(28)
        }
    }
}

/// A journal moment: the photo, your caption, mood and the date.
struct JournalShareCard: View {
    let photo: CGImage?
    let caption: String
    let date: Date
    let mood: Mood?
    let isVideo: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Palette.ink
            if let photo {
                Image(decorative: photo, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: ShareCard.size.width, height: ShareCard.size.height)
                    .clipped()
            }
            LinearGradient(colors: [Palette.scrim.opacity(0), Palette.scrim.opacity(0.75)],
                           startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.heroOn.opacity(0.9))
                    if let mood {
                        Label(mood.title, systemImage: mood.symbol)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Palette.heroOn)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(mood.color.opacity(0.9), in: Capsule())
                    }
                    if isVideo {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Palette.heroOn)
                    }
                }
                if !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundStyle(Palette.heroOn)
                        .lineLimit(4)
                        .minimumScaleFactor(0.7)
                }
                CardFooter()
                    .padding(.top, 6)
            }
            .padding(28)
        }
        .frame(width: ShareCard.size.width, height: ShareCard.size.height)
    }
}
