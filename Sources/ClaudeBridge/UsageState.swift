import ClaudeProtocol
import Foundation

public struct RateWindow: Sendable, Equatable {
    public let usedPercent: Double
    public let resetsAt: Date
}

/// What the hooks and the statusLine wrapper reported about usage. Rate limits are per
/// account, so the last values seen in any session stand until a newer payload replaces them.
public struct UsageState: Sendable, Equatable {
    public private(set) var fiveHour: RateWindow?
    public private(set) var sevenDay: RateWindow?
    /// A statusLine payload after a response came without `rate_limits`: no subscription limits.
    public private(set) var hasResponseWithoutLimits = false
    /// Context fill per session, newest report wins. A statusLine window size is exact and is
    /// kept for the session's later transcript reads; otherwise `ContextWindow` guesses it.
    public private(set) var contextPercents: [String: Int] = [:]
    private var windowSizes: [String: Int] = [:]

    public init() {}

    public mutating func applyStatus(_ payload: JSONValue) {
        guard let sessionID = payload["session_id"]?.stringValue else { return }
        let limits = payload["rate_limits"]
        let five = Self.window(limits?["five_hour"])
        let seven = Self.window(limits?["seven_day"])
        if five != nil || seven != nil {
            fiveHour = five
            sevenDay = seven
            hasResponseWithoutLimits = false
        }
        applyContext(payload["context_window"], sessionID: sessionID)
        let tokens = Self.integer(payload["context_window"]?["total_input_tokens"]) ?? 0
        if five == nil, seven == nil, tokens > 0, fiveHour == nil, sevenDay == nil {
            hasResponseWithoutLimits = true
        }
    }

    public mutating func applyTranscript(sessionID: String, usage: TranscriptUsage) {
        let size =
            windowSizes[sessionID]
            ?? ContextWindow.size(model: usage.model, usedTokens: usage.inputTokens)
        guard size > 0 else { return }
        contextPercents[sessionID] = Self.clampedPercent(
            Double(usage.inputTokens) * 100 / Double(size))
    }

    public mutating func removeSession(id: String) {
        contextPercents[id] = nil
        windowSizes[id] = nil
    }

    public func contextPercent(sessionID: String) -> Int? {
        contextPercents[sessionID]
    }

    private mutating func applyContext(_ context: JSONValue?, sessionID: String) {
        guard let context else { return }
        if let size = Self.integer(context["context_window_size"]), size > 0 {
            windowSizes[sessionID] = size
        }
        guard let percent = Self.double(context["used_percentage"]) else { return }
        contextPercents[sessionID] = Self.clampedPercent(percent)
    }

    static func window(_ value: JSONValue?) -> RateWindow? {
        guard let used = double(value?["used_percentage"]),
            let resets = double(value?["resets_at"])
        else { return nil }
        return RateWindow(usedPercent: used, resetsAt: Date(timeIntervalSince1970: resets))
    }

    static func clampedPercent(_ value: Double) -> Int {
        Int(min(100, max(0, value.rounded(.down))))
    }

    static func double(_ value: JSONValue?) -> Double? {
        guard case .number(let text) = value else { return nil }
        return Double(text)
    }

    static func integer(_ value: JSONValue?) -> Int? {
        double(value).flatMap { $0.isFinite ? Int(exactly: $0.rounded(.down)) : nil }
    }
}
