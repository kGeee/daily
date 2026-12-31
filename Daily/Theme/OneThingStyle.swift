import SwiftUI

/// The One thing look: one color fills the page and says what kind of moment it is.
/// Text on these is `Palette.heroOn`.
extension Palette {
    static let spotFood = Color(light: 0x1D6540, dark: 0x123B26)
    static let spotGym = Color(light: 0xB84A18, dark: 0x5F2A11)
    static let spotRide = Color(light: 0x1D4FA8, dark: 0x16305F)
    /// Work, free time and the end of the day.
    static let spotQuiet = Color(light: 0x2B3350, dark: 0x171C30)
    static let spotEvent = Color(light: 0xA02C60, dark: 0x561A35)
    /// The one big button, the same in light and dark mode.
    static let spotButton = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let spotButtonInk = Color(light: 0x15171C, dark: 0x15171C)
}

/// One of the six wedges in Daily's icon. `raised` is the bigger one that's pulled out.
struct WedgeShape: Shape {
    var turns: Int
    var raised = false

    /// Drawn in the icon's 1024-point space; the wheel sits in the middle 860 points.
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if raised {
            p.move(to: CGPoint(x: 584.3, y: 447.5))
            p.addLine(to: CGPoint(x: 727.4, y: 204.6))
            p.addQuadCurve(to: CGPoint(x: 794.0, y: 189.7), control: CGPoint(x: 752.8, y: 161.5))
            p.addRelativeArc(center: CGPoint(x: 564.02, y: 482.09), radius: 372,
                             startAngle: .degrees(-51.81), delta: .degrees(43.59))
            p.addQuadCurve(to: CGPoint(x: 885.9, y: 479.2), control: CGPoint(x: 935.9, y: 478.8))
            p.addLine(to: CGPoint(x: 604.0, y: 481.7))
            p.addQuadCurve(to: CGPoint(x: 584.3, y: 447.5), control: CGPoint(x: 564.0, y: 482.0))
        } else {
            p.move(to: CGPoint(x: 578.2, y: 530.0))
            p.addLine(to: CGPoint(x: 825.3, y: 536.4))
            p.addQuadCurve(to: CGPoint(x: 866.9, y: 583.4), control: CGPoint(x: 871.3, y: 537.6))
            p.addRelativeArc(center: CGPoint(x: 541.41, y: 529.05), radius: 330,
                             startAngle: .degrees(9.48), delta: .degrees(41.02))
            p.addQuadCurve(to: CGPoint(x: 689.8, y: 771.1), control: CGPoint(x: 713.9, y: 810.4))
            p.addLine(to: CGPoint(x: 560.7, y: 560.4))
            p.addQuadCurve(to: CGPoint(x: 578.2, y: 530.0), control: CGPoint(x: 541.4, y: 529.0))
        }
        p.closeSubpath()
        let scale = min(rect.width, rect.height) / 860
        // Turn around the wheel's center, then fit the wheel to the frame.
        let fit = CGAffineTransform(translationX: -512, y: -512)
            .concatenating(CGAffineTransform(rotationAngle: CGFloat(turns) * .pi / 3))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
        return p.applying(fit)
    }
}

/// The day as Daily's icon: the white slice is now, brighter ones are done, faint ones are still to come.
struct DaySlices: View {
    /// 0...5, or 6 when the day is finished.
    let now: Int
    let symbol: String
    let fill: Color

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let angle = CGFloat(now * 60 - 90) * .pi / 180
            ZStack {
                ForEach(0..<6, id: \.self) { index in
                    if index == now {
                        WedgeShape(turns: index - 1, raised: true)
                            .fill(Palette.heroOn)
                    } else {
                        WedgeShape(turns: index - 2)
                            .fill(Palette.heroOn.opacity(now == 6 ? 1 : (index < now ? 0.55 : 0.25)))
                    }
                }
                if now < 6 {
                    Image(systemName: symbol)
                        .font(.daily(size: side * 0.12, weight: .bold))
                        .foregroundStyle(fill)
                        .offset(x: side * 0.355 * cos(angle), y: side * 0.355 * sin(angle))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// The pictures that take the big spot for food and training.
enum SpotArt {
    /// The drawing that fits a dish's name, or nil for a plain plate.
    static func dish(for name: String) -> String? {
        let n = name.lowercased()
        let words: [(String, [String])] = [
            ("dish-yogurt", ["yogurt", "granola", "oatmeal"]),
            ("dish-curry", ["curry", "tikka", "masala"]),
            ("dish-salmon", ["salmon", "fish", "cod", "trout"]),
            ("dish-cottage", ["cottage"]),
            ("dish-chili", ["chili", "stew", "soup"]),
            ("dish-pasta", ["pasta", "spaghetti", "noodle", "meatball"]),
            ("dish-tacos", ["taco", "burrito", "fajita"]),
            ("dish-eggs", ["eggs", "toast", "omelet"]),
            ("dish-bowl", ["bowl", "rice", "salad", "chicken"])
        ]
        return words.first { $0.1.contains { n.contains($0) } }?.0
    }

    /// The figure that fits a workout, from its name and first lift.
    static func lift(for name: String, firstExercise: String?) -> String {
        let n = (name + " " + (firstExercise ?? "")).lowercased()
        func has(_ words: [String]) -> Bool { words.contains { n.contains($0) } }
        if has(["leg", "squat", "lower", "glute"]) { return "lift-legs" }
        if has(["back", "pull", "row"]) { return "lift-pull" }
        return "lift-push"
    }
}

struct DishPicture: View {
    let name: String

    var body: some View {
        if let asset = SpotArt.dish(for: name) {
            Image(asset).resizable().scaledToFit().accessibilityHidden(true)
        } else {
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                ZStack {
                    Circle().fill(Palette.spotButton)
                    Circle().strokeBorder(Palette.spotFood.opacity(0.18), lineWidth: side * 0.05)
                        .padding(side * 0.07)
                    Image(systemName: "fork.knife")
                        .font(.daily(size: side * 0.32, weight: .bold))
                        .foregroundStyle(Palette.spotFood)
                }
                .frame(width: side, height: side)
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .accessibilityHidden(true)
        }
    }
}

/// The one big white button.
struct SpotButtonStyle: ButtonStyle {
    var fill = Palette.spotButton
    var ink = Palette.spotButtonInk

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.daily(size: 20, weight: .bold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(.horizontal, 20)
            .background(fill, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

/// A small button inside a line or a message.
struct SpotPillStyle: ButtonStyle {
    var fill = Palette.spotButton
    var ink = Palette.spotButtonInk

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.daily(size: 15, weight: .bold))
            .foregroundStyle(ink)
            .padding(.horizontal, 15)
            .frame(minHeight: 44)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A blue ticket with a notch where the leave-by time tears off.
struct TicketShape: Shape {
    var stub: CGFloat = 104

    func path(in rect: CGRect) -> Path {
        let notch: CGFloat = 8
        var p = Path(roundedRect: rect, cornerRadius: 22, style: .continuous)
        let x = rect.maxX - stub
        p = p.subtracting(Path(ellipseIn: CGRect(x: x - notch, y: rect.minY - notch, width: notch * 2, height: notch * 2)))
        p = p.subtracting(Path(ellipseIn: CGRect(x: x - notch, y: rect.maxY - notch, width: notch * 2, height: notch * 2)))
        return p
    }
}
