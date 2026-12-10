import SwiftUI
import VitalCore

public extension MetricCategory {
    var color: Color {
        switch self {
        case .heart: .red
        case .activity: .green
        case .sleep: .indigo
        case .recovery: .teal
        case .mindfulness: .purple
        case .respiratory: .blue
        case .body: .orange
        }
    }
}

public extension SleepStage {
    var color: Color {
        switch self {
        case .awake: .orange
        case .rem: .cyan
        case .core: .blue
        case .deep: .indigo
        case .asleep: .mint
        case .inBed: .gray
        }
    }
}

public enum Platform {
    #if os(watchOS)
    public static let isWatch = true
    #else
    public static let isWatch = false
    #endif
}

public struct Card<Content: View>: View {
    var tint: Color
    @ViewBuilder var content: Content
    public init(tint: Color = .gray, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.content = content()
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: Platform.isWatch ? 4 : 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Platform.isWatch ? 8 : 16)
            .background(tint.opacity(Platform.isWatch ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: Platform.isWatch ? 14 : 20, style: .continuous))
    }
}

/// Persistent marker so synthetic values are never mistaken for the user's own.
public struct DemoBadge: View {
    public init() {}
    public var body: some View {
        Label("Demo Data", systemImage: "testtube.2")
            .font(Platform.isWatch ? .system(size: 11, weight: .semibold) : .caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(.black)
            .background(Color.yellow, in: Capsule())
            .accessibilityIdentifier("demoBadge")
            .accessibilityLabel("Demo data. These values are simulated.")
    }
}

public struct OriginTag: View {
    var origin: DataOrigin
    public init(_ origin: DataOrigin) { self.origin = origin }
    public var body: some View {
        Text(origin.label.uppercased())
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(Capsule().strokeBorder(.secondary.opacity(0.6)))
            .foregroundStyle(.secondary)
            .accessibilityLabel("Data type: \(origin.label)")
    }
}

public struct SectionTitle: View {
    var text: String
    var origin: DataOrigin?
    public init(_ text: String, origin: DataOrigin? = nil) {
        self.text = text
        self.origin = origin
    }
    public var body: some View {
        HStack {
            Text(text).font(.headline)
            Spacer()
            if let origin { OriginTag(origin) }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Stepper caption: one line on iPhone, stacked on Watch where the space between the buttons is narrow.
public struct StepperLabel: View {
    var title: String
    var value: String
    public init(_ title: String, _ value: String) {
        self.title = title
        self.value = value
    }
    public var body: some View {
        #if os(watchOS)
        VStack {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.headline)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
        #else
        Text("\(title): \(value)").font(.subheadline)
        #endif
    }
}

public struct Note: View {
    var text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Loading, empty and error states around any screen that needs the analysis.
public struct DataStateView<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder var content: (HealthAnalysis) -> Content
    public init(@ViewBuilder content: @escaping (HealthAnalysis) -> Content) { self.content = content }

    public var body: some View {
        switch model.state {
        case .failed(let message):
            ContentUnavailableView {
                Label("Could not load", systemImage: "exclamationmark.triangle")
            } description: { Text(message) } actions: {
                Button("Try Again") { Task { await model.refresh() } }
            }
        case .empty where !model.isDemo:
            ScrollView {
                ContentUnavailableView {
                    Label("No health data yet", systemImage: "heart.text.square")
                } description: {
                    Text("Nothing was returned. There may be no records, or access may not be turned on. Health does not tell apps which.")
                } actions: {
                    Button("Allow Health Access") { Task { await model.requestHealthAccess() } }
                    Button("Use Demo Data") { model.update { $0.shared.demoMode = true } }
                }
            }
        default:
            if let analysis = model.analysis { content(analysis) }
            else { ProgressView("Loading").task { if model.analysis == nil { await model.refresh() } } }
        }
    }
}
