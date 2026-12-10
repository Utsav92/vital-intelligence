import SwiftUI
import VitalCore

public struct Ring: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat
    public init(progress: Double, color: Color, lineWidth: CGFloat = 10) {
        self.progress = progress
        self.color = color
        self.lineWidth = lineWidth
    }
    public var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.001), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(.easeOut(duration: 0.6), value: progress)
        .accessibilityHidden(true)
    }
}

/// 0–100 estimate. Shows a dash when unavailable.
public struct ScoreRing: View {
    var title: String
    var score: Double?
    var color: Color
    var size: CGFloat
    public init(_ title: String, score: Double?, color: Color, size: CGFloat = 110) {
        self.title = title
        self.score = score
        self.color = color
        self.size = size
    }
    public var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Ring(progress: (score ?? 0) / 100, color: color, lineWidth: size * 0.1)
                Text(score.map { "\(Int($0.rounded()))" } ?? "—")
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
            }
            .frame(width: size, height: size)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(score.map { "\(Int($0.rounded())) out of 100, estimate" } ?? "Unavailable")
    }
}

/// The app's own goal rings. These are separate from Apple's Activity rings and do not change them.
public struct GoalRings: View {
    var day: DailyHealthSummary?
    var goals: UserGoals
    var size: CGFloat
    public init(day: DailyHealthSummary?, goals: UserGoals, size: CGFloat = 120) {
        self.day = day
        self.goals = goals
        self.size = size
    }
    private var values: [(String, Double?, Double, Color)] {
        [("Energy", day?[.activeEnergy], goals.activeEnergy, .pink),
         ("Exercise", day?[.exerciseMinutes], goals.exerciseMinutes, .green),
         ("Steps", day?[.steps], goals.steps, .cyan)]
    }
    public var body: some View {
        ZStack {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                Ring(progress: (v.1 ?? 0) / max(v.2, 1), color: v.3, lineWidth: size * 0.09)
                    .frame(width: size - CGFloat(i) * size * 0.22, height: size - CGFloat(i) * size * 0.22)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(values.map { "\($0.0) \($0.1.map { Int($0) } ?? 0) of \(Int($0.2))" }.joined(separator: ", "))
    }
}

public struct ScoreBreakdown: View {
    var score: CompositeScore
    var color: Color
    public init(_ score: CompositeScore, color: Color) {
        self.score = score
        self.color = color
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(score.components.filter { $0.weight > 0 }) { c in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(c.name).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(c.score.map { "\(Int($0.rounded()))" } ?? "—").monospacedDigit()
                    }
                    ProgressView(value: (c.score ?? 0) / 100).tint(color)
                    Text("\(c.detail) · weight \(Int((c.weight * 100).rounded()))%").font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Note("Data coverage \(Int((score.coverage * 100).rounded()))% · calculated for \(score.day.formatted(.dateTime.month().day()))")
        }
    }
}
