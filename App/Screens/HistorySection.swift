import Charts
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The altitude and the speed of an aircraft in the last half hour. A finger on a chart shows both at that moment.
struct HistorySection: View {
    let history: [HistoryPoint]
    let clock: CoreClock
    let units: UnitSystem
    @State private var selection: Date?

    var body: some View {
        let selected = selection.flatMap { history.closest(to: clock.timestamp(of: $0)) }
        let altitudes = history.compactMap(\.feet)
        Section {
            VStack(spacing: 18) {
                chart(
                    "Altitude",
                    LineDrawing.Color.heights(from: altitudes.min() ?? 0, to: altitudes.max() ?? 0),
                    selected
                ) {
                    units.text(altitude: $0.altitude)
                } value: {
                    $0.feet.map { units.length($0).value }
                }
                chart("Speed", [.phosphor, .flash], selected) {
                    units.text(speed: $0.groundSpeed)
                } value: {
                    units.speed($0.groundSpeed).value
                }
            }
            .padding(.vertical, 6)
            .sensoryFeedback(.selection, trigger: selected)
        } header: {
            HStack {
                Text("The last half hour")
                Spacer()
                if let selected {
                    Text(clock.date(of: selected.timestamp), format: .dateTime.hour().minute()).monospacedDigit()
                }
            }
        }
    }

    /// - Parameters:
    ///   - colors: From the lowest value to the highest one.
    ///   - selected: Where the finger is. Without a finger, the latest value is above the chart.
    ///   - value: Returns `nil` for a point without a known value.
    private func chart(
        _ title: LocalizedStringKey,
        _ colors: [LineDrawing.Color],
        _ selected: HistoryPoint?,
        text: (HistoryPoint) -> String,
        value: (HistoryPoint) -> Double?
    ) -> some View {
        let points = history.compactMap { point in value(point).map { chartPoint(point, $0) } }
        let gradient = LinearGradient(colors: colors.map { Color($0) }, startPoint: .bottom, endPoint: .top)
        let mark = selected.flatMap { point in value(point).map { chartPoint(point, $0) } }
        return VStack(spacing: 8) {
            LabeledContent(title) {
                if let point = selected ?? history.last {
                    Text(verbatim: text(point))
                        .font(.system(.headline, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(selected == nil ? Color(.ink) : Color(.flash))
                }
            }
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value("Time", point.date), y: .value("Value", point.value))
                        .foregroundStyle(gradient)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if let mark {
                    RuleMark(x: .value("Time", mark.date)).foregroundStyle(Color(.flash).opacity(0.4))
                    PointMark(x: .value("Time", mark.date), y: .value("Value", mark.value))
                        .foregroundStyle(Color(.flash))
                        .symbolSize(90)
                }
            }
            .chartXSelection(value: $selection)
            .frame(height: 104)
        }
    }

    private func chartPoint(_ point: HistoryPoint, _ value: Double) -> ChartPoint {
        ChartPoint(date: clock.date(of: point.timestamp), value: value)
    }
}

private struct ChartPoint: Identifiable {
    let date: Date
    let value: Double

    var id: Date { date }
}

extension HistoryPoint {
    /// `nil` if the altitude is not known.
    fileprivate var feet: Feet? { altitude.isGround ? 0 : altitude.feet }
}
