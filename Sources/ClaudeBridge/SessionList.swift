import ClaudeProtocol
import Foundation

public enum SessionActivity: Sendable, Equatable {
    case running
    case waitingForInput
}

public struct ClaudeSession: Sendable, Equatable, Identifiable {
    public let id: String
    public let projectName: String
    public let activity: SessionActivity
    public let lastSeen: Date
}

/// Sessions known from hook events, most recently active first.
public struct SessionList: Sendable, Equatable {
    public static let staleAfter: TimeInterval = 12 * 60 * 60

    public private(set) var sessions: [ClaudeSession] = []

    public init() {}

    public mutating func apply(_ event: HookEvent, at now: Date) {
        switch event.name {
        case .sessionEnd:
            sessions.removeAll { $0.id == event.sessionID }
        case .sessionStart, .stop:
            record(event, activity: .waitingForInput, at: now)
        case .userPromptSubmit, .permissionRequest, .postToolUse:
            record(event, activity: .running, at: now)
        }
    }

    public mutating func pruneStale(at now: Date) {
        sessions.removeAll { now.timeIntervalSince($0.lastSeen) >= Self.staleAfter }
    }

    private mutating func record(_ event: HookEvent, activity: SessionActivity, at now: Date) {
        sessions.removeAll { $0.id == event.sessionID }
        let session = ClaudeSession(
            id: event.sessionID,
            projectName: event.projectName,
            activity: activity,
            lastSeen: now
        )
        sessions.insert(session, at: 0)
    }
}
