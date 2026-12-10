import SwiftUI
import VitalCore

public struct InsightRow: View {
    var insight: WellnessInsight
    public init(_ insight: WellnessInsight) { self.insight = insight }
    public var body: some View {
        Card(tint: insight.category.color) {
            Text(insight.title).font(.subheadline.weight(.semibold))
            Text(insight.detail).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

public func scorePoints(_ scores: [CompositeScore], last: Int = 30) -> [SeriesPoint] {
    scores.suffix(last).compactMap { s in s.score.map { SeriesPoint(s.day, $0) } }
}

/// Used for wellness, recovery, strain and sleep estimates.
public struct ScoreScreen: View {
    public enum Kind: Sendable { case wellness, recovery, strain }
    var kind: Kind
    public init(_ kind: Kind) { self.kind = kind }

    private var title: String {
        switch kind {
        case .wellness: "Wellness"
        case .recovery: "Recovery"
        case .strain: "Strain"
        }
    }
    private var color: Color {
        switch kind {
        case .wellness: .mint
        case .recovery: .teal
        case .strain: .purple
        }
    }

    public var body: some View {
        DataStateView { analysis in
            let history = switch kind {
            case .wellness: analysis.wellnessHistory
            case .recovery: analysis.recoveryHistory
            case .strain: analysis.strainHistory
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let today = history.last {
                        HStack {
                            Spacer()
                            ScoreRing(kind == .strain ? "Physiological strain" : title, score: today.score, color: color,
                                      size: Platform.isWatch ? 90 : 170)
                            Spacer()
                        }
                        .accessibilityIdentifier("scoreRing")
                        let layout = Platform.isWatch ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                        layout { OriginTag(.estimated); Note("Experimental wellness estimate, not clinically validated.") }
                        if today.score == nil { Text("Not enough information for today's estimate.").font(.subheadline) }
                        if let avg = Stats.mean(history.dropLast().compactMap(\.score)), let s = today.score {
                            Text("Your 30-day average is \(Int(avg.rounded())); today is \(Int(abs(s - avg).rounded())) \(s >= avg ? "above" : "below") it.")
                                .font(.subheadline)
                        }
                        Card(tint: color) {
                            SectionTitle("Contributing factors")
                            ScoreBreakdown(today, color: color)
                        }
                    }
                    ForEach([7, 30], id: \.self) { days in
                        Card(tint: color) {
                            SectionTitle("\(days)-day trend")
                            TrendChart(scorePoints(history, last: days), color: color, unit: "of 100", style: .area)
                        }
                    }
                    switch kind {
                    case .recovery:
                        ForEach(analysis.insights.filter { $0.category == .recovery || $0.category == .activity }) { InsightRow($0) }
                        NavigationLink { CheckInView() } label: { Label("Report soreness and fatigue", systemImage: "square.and.pencil") }
                        Note("This estimate cannot tell you whether any exercise intensity is medically safe.")
                    case .strain:
                        Note("Physiological strain compares body signals with your usual pattern. It is not the same as psychological stress and does not assess anxiety, depression or any condition.")
                        NavigationLink { BreathingView() } label: { Label("Breathing session", systemImage: "wind") }
                        NavigationLink { MindfulnessHistoryView() } label: { Label("Mood and mindfulness history", systemImage: "brain.head.profile") }
                        NavigationLink { CheckInView() } label: { Label("Check in", systemImage: "face.smiling") }
                    case .wellness:
                        Note("Weights: sleep, recovery, activity balance, cardio consistency and how you feel. Missing parts are left out and the rest re-weighted. It says nothing about disease risk or safety.")
                    }
                }
                .padding(.horizontal)
            }
        }
        .navigationTitle(title)
    }
}

public struct MindfulnessHistoryView: View {
    @Environment(AppModel.self) private var model
    public init() {}
    public var body: some View {
        let _ = model.storeRevision
        List {
            Section("Mindful minutes, 30 days") {
                TrendChart(model.data.series(.mindfulMinutes, last: 30), color: .purple, unit: "min", style: .bar)
            }
            Section("Breathing sessions") {
                let sessions = model.store.breathingSessions()
                if sessions.isEmpty { Text("None yet").foregroundStyle(.secondary) }
                ForEach(sessions.prefix(20), id: \.date) {
                    LabeledContent($0.date.formatted(date: .abbreviated, time: .shortened), value: MetricFormatter.clock($0.seconds))
                }
            }
            Section("Self-reported mood") {
                let entries = model.store.checkIns().values.sorted { $0.day > $1.day }
                if entries.isEmpty { Text("No check-ins yet").foregroundStyle(.secondary) }
                ForEach(entries.prefix(20), id: \.day) {
                    LabeledContent($0.day.formatted(.dateTime.month().day()), value: "Mood \($0.mood) · stress \($0.stress)")
                }
            }
        }
        .navigationTitle("Mindfulness")
    }
}
