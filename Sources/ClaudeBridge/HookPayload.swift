import ClaudeProtocol
import Foundation

/// What the notch needs from one permission request. `tool_input` itself is reduced to a
/// one-line summary and a fingerprint here and never stored or logged.
public struct ApprovalRequest: Sendable, Equatable, Identifiable {
    public let id: String
    public let sessionID: String
    public let projectName: String
    public let toolName: String
    public let summary: String
    public let toolUseID: String?
    public let inputFingerprint: Int
    public let receivedAt: Date
}

public struct HookEvent: Sendable, Equatable {
    public let name: HookEventName
    public let sessionID: String
    public let projectName: String
    public let toolName: String?
    public let toolUseID: String?
    public let inputFingerprint: Int?
    /// PostToolUse adds `answers` to an AskUserQuestion input, so only `questions` still matches.
    public let questionsFingerprint: Int?
    public let transcriptPath: String?
}

enum HookPayload {
    static let summaryLimit = 240
    static let summaryKeys = ["command", "file_path", "notebook_path", "path", "url", "pattern"]

    static func approvalRequest(id: String, payload: JSONValue, now: Date) -> ApprovalRequest? {
        guard let sessionID = payload["session_id"]?.stringValue,
            let toolName = payload["tool_name"]?.stringValue
        else { return nil }
        let input = payload["tool_input"] ?? .null
        return ApprovalRequest(
            id: id,
            sessionID: sessionID,
            projectName: projectName(cwd: payload["cwd"]?.stringValue),
            toolName: toolName,
            summary: summary(of: input),
            toolUseID: payload["tool_use_id"]?.stringValue,
            inputFingerprint: input.hashValue,
            receivedAt: now
        )
    }

    static func event(payload: JSONValue) -> HookEvent? {
        guard let nameText = payload["hook_event_name"]?.stringValue,
            let name = HookEventName(rawValue: nameText),
            let sessionID = payload["session_id"]?.stringValue
        else { return nil }
        let input = payload["tool_input"]
        return HookEvent(
            name: name,
            sessionID: sessionID,
            projectName: projectName(cwd: payload["cwd"]?.stringValue),
            toolName: payload["tool_name"]?.stringValue,
            toolUseID: payload["tool_use_id"]?.stringValue,
            inputFingerprint: input?.hashValue,
            questionsFingerprint: input?["questions"]?.hashValue,
            transcriptPath: payload["transcript_path"]?.stringValue
        )
    }

    static func projectName(cwd: String?) -> String {
        guard let cwd, !cwd.isEmpty else { return "?" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? cwd : name
    }

    /// Bash shows its command, file tools their path; other tools show the first known field.
    static func summary(of input: JSONValue) -> String {
        let text = summaryKeys.lazy.compactMap { input[$0]?.stringValue }.first ?? ""
        // Lines are joined, not dropped: a hidden second line of a Bash command must stay visible.
        let collapsed = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ↵ ")
        return collapsed.count > summaryLimit
            ? String(collapsed.prefix(summaryLimit)) + "…" : collapsed
    }
}
