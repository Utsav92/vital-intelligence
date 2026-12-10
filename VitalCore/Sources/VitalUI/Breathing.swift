import SwiftUI
import VitalCore

public struct BreathingView: View {
    @Environment(AppModel.self) private var model
    private enum Phase { case idle, running, paused, finished }
    @State private var phase = Phase.idle
    @State private var elapsed = 0.0
    @State private var haptics = true

    public init() {}
    private var pattern: BreathingPattern { model.settings.breathing }

    public var body: some View {
        let position = pattern.position(at: elapsed)
        let scale: Double = switch position.phase {
        case .inhale: 0.45 + 0.55 * position.progress
        case .hold: 1
        case .exhale: 1 - 0.55 * position.progress
        }
        ScrollView {
            VStack(spacing: Platform.isWatch ? 8 : 20) {
                ZStack {
                    Circle().fill(Color.purple.opacity(0.18))
                    Circle().fill(Color.purple.gradient).scaleEffect(phase == .idle ? 0.45 : scale)
                        .animation(.linear(duration: 0.1), value: elapsed)
                    Text(phase == .idle ? "Ready" : phase == .finished ? "Done" : position.phase.rawValue)
                        .font(Platform.isWatch ? .headline : .title2.bold())
                        .accessibilityIdentifier("breathingPhase")
                }
                .frame(width: Platform.isWatch ? 110 : 240, height: Platform.isWatch ? 110 : 240)

                Text(MetricFormatter.clock(max(0, pattern.minutes * 60 - elapsed).rounded(.up)))
                    .font(.title3.monospacedDigit())
                    .accessibilityLabel("Time remaining")

                HStack {
                    switch phase {
                    case .idle, .finished:
                        Button("Start") { elapsed = 0; phase = .running }.accessibilityIdentifier("breathingStart")
                    case .running:
                        Button("Pause") { phase = .paused }.accessibilityIdentifier("breathingPause")
                        Button("Stop", role: .destructive) { finish() }.accessibilityIdentifier("breathingStop")
                    case .paused:
                        Button("Resume") { phase = .running }.accessibilityIdentifier("breathingResume")
                        Button("Stop", role: .destructive) { finish() }.accessibilityIdentifier("breathingStop")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)

                if phase == .idle || phase == .finished {
                    setting("Inhale", \.inhale, 2...8, "s")
                    setting("Hold", \.hold, 0...6, "s")
                    setting("Exhale", \.exhale, 2...10, "s")
                    setting("Length", \.minutes, 1...20, "min")
                    Toggle("Haptics", isOn: $haptics)
                    Note("Breathe comfortably. Stop if you feel dizzy or unwell.")
                }
            }
            .padding()
        }
        .navigationTitle("Breathe")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(trigger: position.phase) { _, new in
            haptics && phase == .running ? (new == .inhale ? .increase : .decrease) : nil
        }
        .task(id: phase) {
            guard phase == .running else { return }
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let now = clock.now
                let step = last.duration(to: now).components
                last = now
                if Task.isCancelled { return }
                elapsed += Double(step.seconds) + Double(step.attoseconds) / 1e18
                if elapsed >= pattern.minutes * 60 { finish(); return }
            }
        }
    }

    private func finish() {
        if elapsed >= 10 { model.addBreathing(seconds: elapsed) }
        phase = .finished
    }

    private func setting(_ title: String, _ key: WritableKeyPath<BreathingPattern, Double>, _ range: ClosedRange<Double>, _ unit: String) -> some View {
        Stepper(value: Binding(get: { pattern[keyPath: key] }, set: { v in model.update { $0.breathing[keyPath: key] = v } }),
                in: range, step: 1) {
            StepperLabel(title, "\(Int(pattern[keyPath: key])) \(unit)")
        }
    }
}
