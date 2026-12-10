import Foundation

/// App-level state shared between devices. No raw health records are ever included.
public struct SyncPayload: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public var version = SyncPayload.currentVersion
    public var id = UUID()
    public var sentAt: Date
    public var settings: SharedSettings?
    public var summary: Summary?
    public var workoutStatus: String?

    public struct Summary: Codable, Sendable, Equatable {
        public var wellness: Double?
        public var recovery: Double?
        public var isDemo: Bool
        public var day: Date
        public init(wellness: Double?, recovery: Double?, isDemo: Bool, day: Date) {
            self.wellness = wellness
            self.recovery = recovery
            self.isDemo = isDemo
            self.day = day
        }
    }

    public init(sentAt: Date = .now, settings: SharedSettings? = nil, summary: Summary? = nil, workoutStatus: String? = nil) {
        self.sentAt = sentAt
        self.settings = settings
        self.summary = summary
        self.workoutStatus = workoutStatus
    }
}

public enum SyncReceiveResult: Equatable, Sendable { case accepted, duplicate, stale, versionMismatch, malformed }

/// Pure receive-side rules: version check, duplicate suppression and last-writer-wins for settings.
public struct SyncInbox: Sendable {
    private var seen: [UUID] = []
    private var newestSettings = Date.distantPast
    public init() {}

    public static func encode(_ payload: SyncPayload) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(payload) else { return [:] }
        return ["v": payload.version, "payload": data]
    }

    public mutating func receive(_ message: [String: Any]) -> (SyncReceiveResult, SyncPayload?) {
        guard let version = message["v"] as? Int, let data = message["payload"] as? Data else { return (.malformed, nil) }
        guard version == SyncPayload.currentVersion else { return (.versionMismatch, nil) }
        guard let payload = try? JSONDecoder().decode(SyncPayload.self, from: data) else { return (.malformed, nil) }
        guard !seen.contains(payload.id) else { return (.duplicate, nil) }
        seen.append(payload.id)
        if seen.count > 100 { seen.removeFirst() }
        if payload.settings != nil {
            guard payload.sentAt > newestSettings else { return (.stale, nil) }
            newestSettings = payload.sentAt
        }
        return (.accepted, payload)
    }
}

public enum Delivery: Sendable {
    /// Latest state wins; delivered when the other side next wakes.
    case latestState
    /// Only meaningful right now; dropped when unreachable.
    case immediate
    /// Queued and delivered in order, even if the app is not running.
    case guaranteed
}

@MainActor
public protocol SyncTransport: AnyObject {
    var statusDescription: String { get }
    var onReceive: (@MainActor ([String: Any]) -> Void)? { get set }
    func activate()
    func send(_ message: [String: Any], delivery: Delivery) throws
}

/// In-process transport for tests and for checking the sync rules without a paired device.
@MainActor
public final class LoopbackTransport: SyncTransport {
    public var onReceive: (@MainActor ([String: Any]) -> Void)?
    public weak var peer: LoopbackTransport?
    public var isReachable = true
    private var deferred: [String: Any]?
    public init() {}
    public var statusDescription: String { "Local loopback" }
    public func activate() {}
    public func send(_ message: [String: Any], delivery: Delivery) throws {
        guard let peer else { return }
        if isReachable { peer.onReceive?(message) }
        else if delivery != .immediate { deferred = message }
    }
    public func reconnect() {
        isReachable = true
        if let deferred { peer?.onReceive?(deferred) }
        deferred = nil
    }
}

#if canImport(WatchConnectivity)
import WatchConnectivity

/// WCSession wrapper. All callbacks hop to the main actor as Data to stay Sendable.
@MainActor
public final class WatchSessionTransport: NSObject, SyncTransport {
    public var onReceive: (@MainActor ([String: Any]) -> Void)?
    private var pending: [String: Any]?
    public override init() { super.init() }

    public var statusDescription: String {
        guard WCSession.isSupported() else { return "Not supported on this device" }
        let s = WCSession.default
        guard s.activationState == .activated else { return "Not activated" }
        #if os(iOS)
        if !s.isPaired { return "No paired Apple Watch" }
        if !s.isWatchAppInstalled { return "Watch app not installed" }
        #endif
        return s.isReachable ? "Connected" : "Companion not reachable; updates are queued"
    }

    public func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    public func send(_ message: [String: Any], delivery: Delivery) throws {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            if delivery == .latestState { pending = message }
            return
        }
        switch delivery {
        case .latestState: try session.updateApplicationContext(message)
        case .immediate: if session.isReachable { session.sendMessage(message, replyHandler: nil, errorHandler: nil) }
        case .guaranteed: session.transferUserInfo(message)
        }
    }

    nonisolated private func deliver(_ message: [String: Any]) {
        guard let version = message["v"] as? Int, let data = message["payload"] as? Data else { return }
        Task { @MainActor in self.onReceive?(["v": version, "payload": data]) }
    }

    private func activated() {
        deliver(WCSession.default.receivedApplicationContext)
        if let pending { try? send(pending, delivery: .latestState) }
        pending = nil
    }
}

extension WatchSessionTransport: WCSessionDelegate {
    nonisolated public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.activated() }
    }
    nonisolated public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { deliver(applicationContext) }
    nonisolated public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { deliver(message) }
    nonisolated public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { deliver(userInfo) }
    #if os(iOS)
    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated public func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
#endif
