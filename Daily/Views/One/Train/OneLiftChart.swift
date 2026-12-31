#if os(iOS)
import SwiftUI
import Charts

/// A lift over the last months: one line, with only the first and the latest number written on it.
struct OneLiftChart: View {
    let rise: OneTrain.Rise

    var body: some View {
        let values: [Double] = rise.points.map { rise.value($0) }
        let low: Double = values.min() ?? 0
        let high: Double = values.max() ?? 1
        let pad: Double = max((high - low) * 0.35, 2)
        let bottom: Double = max(low - pad, 0)
        Chart {
            ForEach(rise.points) { point in
                LineMark(x: .value("Date", point.date), y: .value("Amount", rise.value(point)))
                    .foregroundStyle(Palette.gym)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(dots) { point in
                PointMark(x: .value("Date", point.date), y: .value("Amount", rise.value(point)))
                    .foregroundStyle(Palette.gym)
                    .symbolSize(70)
            }
            if let first = rise.points.first {
                PointMark(x: .value("Date", first.date), y: .value("Amount", rise.value(first)))
                    .foregroundStyle(Palette.gym)
                    .symbolSize(70)
                    .annotation(position: .top, alignment: .leading, spacing: 6) {
                        Text(Coach.format(rise.value(first)))
                            .font(.daily(size: 14))
                            .foregroundStyle(Palette.muted)
                    }
            }
            if let last = rise.points.last {
                PointMark(x: .value("Date", last.date), y: .value("Amount", rise.value(last)))
                    .foregroundStyle(Palette.gym)
                    .symbolSize(150)
                    .annotation(position: .top, alignment: .trailing, spacing: 6) {
                        Text(OneTrain.size(rise.value(last), unit: rise.unit))
                            .font(.daily(size: 15, weight: .bold))
                            .foregroundStyle(Palette.ink)
                    }
            }
        }
        .chartYScale(domain: bottom...(high + pad))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
    }

    /// A dot per workout until they'd run together.
    private var dots: [LiftPoint] { rise.points.count > 14 ? [] : rise.points }

    private var summary: String {
        guard let first = rise.points.first else { return "" }
        let start = OneTrain.size(rise.value(first), unit: rise.unit)
        let end = OneTrain.size(rise.latest, unit: rise.unit)
        return "\(rise.exercise) from \(start) to \(end) over \(rise.points.count) workouts"
    }
}

#endif
