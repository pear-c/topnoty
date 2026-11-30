import ClaudeProtocol
import Foundation

public struct DecidedRequest: Sendable, Equatable {
    public let request: ApprovalRequest
    public let decision: Decision
    public let decidedAt: Date
}

/// Pending requests in arrival order. Only the first is shown; a decision stays on screen for
/// `decisionDisplay` before the next one appears.
public struct ApprovalQueue: Sendable, Equatable {
    public static let decisionDisplay: TimeInterval = 2
    static let allowedMemoryLimit = 32

    public private(set) var pending: [ApprovalRequest] = []
    public private(set) var lastDecision: DecidedRequest?
    private var recentlyAllowed: [ApprovalRequest] = []

    public init() {}

    public var count: Int { pending.count }

    public var current: ApprovalRequest? { pending.first }

    public func isShowingDecision(at now: Date) -> Bool {
        guard let lastDecision else { return false }
        return now.timeIntervalSince(lastDecision.decidedAt) < Self.decisionDisplay
    }

    public mutating func enqueue(_ request: ApprovalRequest) {
        pending.append(request)
    }

    /// Removes the request and returns it so the caller can send the reply.
    public mutating func decide(id: String, _ decision: Decision, at now: Date) -> ApprovalRequest?
    {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return nil }
        let request = pending.remove(at: index)
        lastDecision = DecidedRequest(request: request, decision: decision, decidedAt: now)
        if decision == .allow {
            recentlyAllowed = Array((recentlyAllowed + [request]).suffix(Self.allowedMemoryLimit))
        }
        return request
    }

    public mutating func clearDecision() {
        lastDecision = nil
    }

    @discardableResult
    public mutating func remove(id: String) -> ApprovalRequest? {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return nil }
        return pending.remove(at: index)
    }

    /// A finished turn leaves no request waiting in that session.
    public mutating func removeAll(sessionID: String) -> [ApprovalRequest] {
        let removed = pending.filter { $0.sessionID == sessionID }
        pending.removeAll { $0.sessionID == sessionID }
        recentlyAllowed.removeAll { $0.sessionID == sessionID }
        return removed
    }

    /// A tool ran, so the request that asked for it was answered somewhere (often the terminal).
    public mutating func resolveAfterToolUse(_ event: HookEvent) -> ApprovalRequest? {
        if let index = Self.bestMatch(for: event, in: recentlyAllowed, allowsFallback: false) {
            recentlyAllowed.remove(at: index)
            return nil
        }
        guard let index = Self.bestMatch(for: event, in: pending, allowsFallback: true) else {
            return nil
        }
        return pending.remove(at: index)
    }

    /// PermissionRequest carries no `tool_use_id`, so matching falls back to the same tool and
    /// input in the session, then to its oldest request for that tool. The fallback can drop a
    /// parallel request early; that only returns it to the terminal prompt, never decides it.
    /// Allowed requests match exactly only, so a loose match never hides a pending one's event.
    static func bestMatch(
        for event: HookEvent, in requests: [ApprovalRequest], allowsFallback: Bool
    ) -> Int? {
        let candidates = requests.indices.filter {
            requests[$0].sessionID == event.sessionID && requests[$0].toolName == event.toolName
        }
        if let toolUseID = event.toolUseID,
            let exact = candidates.first(where: { requests[$0].toolUseID == toolUseID })
        {
            return exact
        }
        if let fingerprint = event.inputFingerprint,
            let same = candidates.first(where: { requests[$0].inputFingerprint == fingerprint })
        {
            return same
        }
        return allowsFallback ? candidates.first : nil
    }
}
