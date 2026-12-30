import SwiftUI

/// The weight you're lifting, drawn: a loaded bar, dumbbells, a kettlebell or a machine's stack.
/// Used big on the workout screen and tiny on the Lock Screen card.
struct GearView: View {
    struct Colors {
        var steel: Color
        var dark: Color
        var mid: Color
        var label: Color
    }

    /// `LoadKind` raw value: barbell, dumbbell, kettlebell, machine (bodyweight draws nothing).
    let kind: String
    let weight: Double
    /// Plates on one side of the bar, biggest first.
    var plates: [Double] = []
    /// Points per design unit; the drawings are laid out for a 393-wide screen.
    var unit: CGFloat = 1
    let colors: Colors
    /// Font for the numbers on the weights; nil leaves them out (too small to read).
    var font: ((CGFloat) -> Font)? = nil

    var body: some View {
        switch kind {
        case "barbell": bar
        case "dumbbell":
            HStack(spacing: 52 * unit) {
                dumbbell
                dumbbell
            }
        case "kettlebell": bell
        case "machine": stack
        default: EmptyView()
        }
    }

    /// The height of the drawing in design units, so screens can stand it on something.
    static func height(kind: String, weight: Double, plates: [Double]) -> CGFloat {
        switch kind {
        case "barbell": return plates.first.map { plateSize($0).height } ?? 26
        case "dumbbell": return headHeight(weight)
        case "kettlebell": return 172 * bellScale(weight)
        case "machine": return CGFloat(rows(weight)) * 12 + 13
        default: return 0
        }
    }

    // MARK: Bar

    static func plateSize(_ plate: Double) -> CGSize {
        switch plate {
        case 45...: return CGSize(width: 27, height: 170)
        case 35...: return CGSize(width: 25, height: 146)
        case 25...: return CGSize(width: 23, height: 122)
        case 10...: return CGSize(width: 17, height: 90)
        case 5...: return CGSize(width: 14, height: 70)
        default: return CGSize(width: 12, height: 54)
        }
    }

    private var bar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4 * unit)
                .fill(colors.steel)
                .frame(width: 440 * unit, height: 14 * unit)
            HStack(spacing: unit) {
                ForEach(Array(plates.enumerated().reversed()), id: \.offset) { index, plate in
                    plateView(plate, index: index, isLeft: true)
                }
                collar
                Color.clear.frame(width: 174 * unit, height: 1)
                collar
                ForEach(Array(plates.enumerated()), id: \.offset) { index, plate in
                    plateView(plate, index: index, isLeft: false)
                }
            }
            .fixedSize()
        }
    }

    private var collar: some View {
        RoundedRectangle(cornerRadius: 3 * unit)
            .fill(colors.steel)
            .frame(width: 9 * unit, height: 26 * unit)
    }

    private func plateView(_ plate: Double, index: Int, isLeft: Bool) -> some View {
        let size = Self.plateSize(plate)
        return RoundedRectangle(cornerRadius: 7 * unit, style: .continuous)
            .fill(index % 2 == 0 ? colors.dark : colors.mid)
            .frame(width: size.width * unit, height: size.height * unit)
            .overlay {
                if let font {
                    Text(Self.number(plate))
                        .font(font((size.width > 16 ? 14 : 11) * unit))
                        .foregroundStyle(colors.label)
                        .fixedSize()
                        .rotationEffect(.degrees(isLeft ? -90 : 90))
                }
            }
            .transition(.offset(x: (isLeft ? -90 : 90) * unit).combined(with: .opacity))
    }

    // MARK: Dumbbells

    static func headHeight(_ weight: Double) -> CGFloat { 46 + CGFloat(min(max(weight, 5), 120)) * 0.7 }

    private var dumbbell: some View {
        let height = Self.headHeight(weight) * unit
        return ZStack {
            RoundedRectangle(cornerRadius: 6 * unit)
                .fill(colors.steel)
                .frame(width: 70 * unit, height: 18 * unit)
            HStack(spacing: 56 * unit) {
                head(height)
                head(height)
            }
        }
        .fixedSize()
    }

    private func head(_ height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 10 * unit, style: .continuous)
            .fill(colors.dark)
            .frame(width: 38 * unit, height: height)
            .overlay { number(size: 17) }
    }

    // MARK: Kettlebell

    static func bellScale(_ weight: Double) -> CGFloat { 0.85 + CGFloat(min(weight, 110)) / 200 }

    private var bell: some View {
        let s = Self.bellScale(weight) * unit
        return ZStack(alignment: .bottom) {
            BellHandle()
                .stroke(colors.steel, style: StrokeStyle(lineWidth: 15 * s, lineCap: .round, lineJoin: .round))
                .frame(width: 76 * s, height: 68 * s)
                .offset(y: -98 * s)
            BellBody()
                .fill(colors.dark)
                .frame(width: 110 * s, height: 108 * s)
            Circle()
                .fill(colors.mid)
                .frame(width: 56 * s, height: 56 * s)
                .overlay { number(size: 25 * Self.bellScale(weight)) }
                .offset(y: -26 * s)
        }
        .frame(width: 110 * s, height: 172 * s, alignment: .bottom)
    }

    // MARK: Stack

    /// Pounds in one row of the drawn stack.
    static func rowWeight(_ weight: Double) -> Double {
        if weight <= 80 { return 5 }
        if weight <= 160 { return 10 }
        return 20
    }

    static let stackRows = 16

    static func rows(_ weight: Double) -> Int {
        min(max(Int((weight / rowWeight(weight)).rounded()), 1), stackRows)
    }

    private var stack: some View {
        VStack(spacing: unit) {
            RoundedRectangle(cornerRadius: 4 * unit)
                .fill(colors.steel)
                .frame(width: 40 * unit, height: 12 * unit)
            ForEach(0..<Self.rows(weight), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 3 * unit)
                    .fill(colors.dark)
                    .frame(width: 150 * unit, height: 11 * unit)
            }
        }
        .overlay {
            let size = min(30, CGFloat(Self.rows(weight)) * 8)
            number(size: size).padding(.top, 13 * unit)
        }
        .fixedSize()
    }

    // MARK: Numbers

    @ViewBuilder
    private func number(size: CGFloat) -> some View {
        if let font, weight > 0 {
            Text(Self.number(weight))
                .font(font(size * unit))
                .foregroundStyle(colors.label)
                .lineLimit(1)
                .fixedSize()
        }
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}

/// The part of a kettlebell you hold: a rounded arch.
private struct BellHandle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let corner = min(rect.width, rect.height) * 0.38
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + corner))
        p.addQuadCurve(to: CGPoint(x: rect.minX + corner, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - corner, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + corner), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

/// A ball with a flat foot.
private struct BellBody: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + w * x, y: rect.minY + h * y) }
        p.move(to: at(0.2, 0))
        p.addCurve(to: at(0.18, 0.96), control1: at(-0.09, 0.2), control2: at(-0.07, 0.76))
        p.addQuadCurve(to: at(0.26, 1), control: at(0.21, 1))
        p.addLine(to: at(0.74, 1))
        p.addQuadCurve(to: at(0.82, 0.96), control: at(0.79, 1))
        p.addCurve(to: at(0.8, 0), control1: at(1.07, 0.76), control2: at(1.09, 0.2))
        p.closeSubpath()
        return p
    }
}
