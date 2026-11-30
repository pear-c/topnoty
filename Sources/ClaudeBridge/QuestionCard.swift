import ClaudeProtocol
import Foundation

/// A question Claude Code asks in the terminal, shown read-only. It never produces a decision.
public struct QuestionCard: Sendable, Equatable, Identifiable {
    public let id: String
    public let sessionID: String
    public let projectName: String
    public let toolName: String
    /// Nil when the input has an unknown shape; the card then shows only the tool name.
    public let question: String?
    public let header: String?
    public let additionalQuestionCount: Int
    public let optionLabels: [String]
    public let toolUseID: String?
    public let questionsFingerprint: Int?
    public let receivedAt: Date
}

enum QuestionPayload {
    static let maximumOptions = 4
    static let questionLimit = 300
    static let labelLimit = 80

    static func isQuestion(_ payload: JSONValue) -> Bool {
        payload["hook_event_name"]?.stringValue == HookEventName.permissionRequest.rawValue
            && ClaudeProtocol.isQuestionTool(payload["tool_name"]?.stringValue)
    }

    static func card(id: String, payload: JSONValue, now: Date) -> QuestionCard? {
        guard let sessionID = payload["session_id"]?.stringValue,
            let toolName = payload["tool_name"]?.stringValue
        else { return nil }
        let questions = payload["tool_input"]?["questions"]?.arrayValue ?? []
        let first = questions.first
        let question = first?["question"]?.stringValue.map { singleLine($0, limit: questionLimit) }
        let labels = (first?["options"]?.arrayValue ?? [])
            .compactMap { $0["label"]?.stringValue }
            .prefix(maximumOptions)
            .map { singleLine($0, limit: labelLimit) }
        let isKnownShape = question?.isEmpty == false
        return QuestionCard(
            id: id,
            sessionID: sessionID,
            projectName: HookPayload.projectName(cwd: payload["cwd"]?.stringValue),
            toolName: toolName,
            question: isKnownShape ? question : nil,
            header: isKnownShape
                ? first?["header"]?.stringValue.map { singleLine($0, limit: labelLimit) } : nil,
            additionalQuestionCount: isKnownShape ? max(0, questions.count - 1) : 0,
            optionLabels: isKnownShape ? Array(labels) : [],
            toolUseID: payload["tool_use_id"]?.stringValue,
            questionsFingerprint: payload["tool_input"]?["questions"]?.hashValue,
            receivedAt: now
        )
    }

    static func singleLine(_ text: String, limit: Int) -> String {
        let joined = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)) + "…" : joined
    }
}

/// Question cards in arrival order, cleared by the same events as approvals.
public struct QuestionQueue: Sendable, Equatable {
    public private(set) var cards: [QuestionCard] = []

    public init() {}

    public var count: Int { cards.count }

    public var current: QuestionCard? { cards.first }

    public mutating func enqueue(_ card: QuestionCard) {
        cards.append(card)
    }

    /// Hides the card on screen only; Claude Code keeps waiting for the terminal answer.
    public mutating func dismiss(id: String) {
        cards.removeAll { $0.id == id }
    }

    public mutating func removeAll(sessionID: String) {
        cards.removeAll { $0.sessionID == sessionID }
    }

    /// The question was answered: prefer `tool_use_id`, then the same questions, then the
    /// session's oldest card.
    public mutating func resolveAfterToolUse(_ event: HookEvent) {
        guard ClaudeProtocol.isQuestionTool(event.toolName) else { return }
        let candidates = cards.indices.filter { cards[$0].sessionID == event.sessionID }
        let index =
            candidates.first { event.toolUseID != nil && cards[$0].toolUseID == event.toolUseID }
            ?? candidates.first {
                event.questionsFingerprint != nil
                    && cards[$0].questionsFingerprint == event.questionsFingerprint
            }
            ?? candidates.first
        if let index { cards.remove(at: index) }
    }
}
