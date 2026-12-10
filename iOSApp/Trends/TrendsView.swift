import SwiftUI
import VitalCore
import VitalUI

struct TrendsView: View {
    @Environment(AppModel.self) private var model
    @State private var range = 30
    @State private var primary = HealthMetric.restingHeartRate
    @State private var compare = HealthMetric.hrvSDNN

    private static let choices: [HealthMetric] = [.restingHeartRate, .hrvSDNN, .steps, .activeEnergy, .exerciseMinutes,
                                                  .respiratoryRate, .oxygenSaturation, .wristTemperature, .vo2Max]

    var body: some View {
        DataStateView { analysis in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Range", selection: $range) {
                        Text("Day").tag(1)
                        Text("Week").tag(7)
                        Text("Month").tag(30)
                        Text("90 days").tag(90)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("trendRange")

                    if range == 1 {
                        Card(tint: .red) {
                            SectionTitle("Heart rate today", origin: model.data.origin)
                            if model.data.todayHeartRate.isEmpty { Text("No heart rate recorded today") }
                            else {
                                HeartTimeline(model.data.todayHeartRate.map { ($0.start.timeIntervalSince(analysis.today) / 3600, $0.value) })
                                Note("Hours since midnight · bpm")
                            }
                        }
                    } else {
                        chart($primary, analysis)
                        chart($compare, analysis)
                        Card {
                            SectionTitle("Comparison")
                            let pairs = model.data.days.suffix(range).compactMap { d in d[primary].flatMap { a in d[compare].map { (a, $0) } } }
                            if let r = Stats.pearson(pairs.map(\.0), pairs.map(\.1)) {
                                Text("Correlation r = \(r.formatted(.number.precision(.fractionLength(2)))) across \(pairs.count) days")
                                Note("Association only; it does not show that one causes the other.")
                            } else {
                                Text("At least 10 days with both metrics are needed.").font(.subheadline)
                            }
                        }
                        Card(tint: .mint) {
                            SectionTitle("Wellness estimate", origin: .estimated)
                            TrendChart(scorePoints(analysis.wellnessHistory, last: min(range, 30)), color: .mint, unit: "of 100", style: .area)
                            if range > 30 { Note("Estimates are calculated for the latest 30 days.") }
                        }
                    }
                }
                .padding()
            }
        }
        .navigationTitle("Trends")
    }

    private func chart(_ metric: Binding<HealthMetric>, _ analysis: HealthAnalysis) -> some View {
        let m = metric.wrappedValue
        let base = analysis.baselines[m]
        return Card(tint: m.category.color) {
            Picker("Metric", selection: metric) {
                ForEach(Self.choices) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            TrendChart(model.data.series(m, last: range, units: model.units), color: m.category.color,
                       unit: MetricFormatter.convert(0, m, model.units).1, style: m.aggregation == .sum ? .bar : .line,
                       baseline: base?.isReliable == true && m.aggregation != .sum && model.units == .metric ? base?.band : nil,
                       showAverage: range > 7)
        }
    }
}
