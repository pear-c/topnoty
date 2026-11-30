import Foundation

public enum ClaudeProtocol {
    public static let version = 1
    /// Hook stdin carries `tool_input`, and a Write call can hold a whole file.
    public static let maximumMessageBytes = 8 * 1024 * 1024
    public static let maximumReplyBytes = 4 * 1024
    public static let maximumIDLength = 64

    /// U1 (2026-11-30): Claude Code shows its own prompt while the hook waits, so a long wait
    /// never blocks the terminal.
    public static let permissionWaitSeconds: TimeInterval = 300
    /// Must stay above `permissionWaitSeconds`, or Claude Code kills the hook first.
    public static let permissionHookTimeoutSeconds = 310
    public static let eventHookTimeoutSeconds = 5

    /// Allowing this tool only lets Claude Code show its question; the answer is typed in the
    /// terminal. The hook reports it and passes instead of waiting for a decision.
    public static let questionToolName = "AskUserQuestion"

    public static func isQuestionTool(_ toolName: String?) -> Bool {
        toolName == questionToolName
    }
}

public enum HookEventName: String, Sendable, CaseIterable {
    case permissionRequest = "PermissionRequest"
    case postToolUse = "PostToolUse"
    case sessionStart = "SessionStart"
    case userPromptSubmit = "UserPromptSubmit"
    case stop = "Stop"
    case sessionEnd = "SessionEnd"

    public var usesToolMatcher: Bool {
        self == .permissionRequest || self == .postToolUse
    }
}

public enum BridgePaths {
    public static let directoryName = "TopNoty"
    public static let socketName = "bridge.sock"

    public static func socketURL(home: URL) -> URL {
        home.appending(path: "Library/Application Support", directoryHint: .isDirectory)
            .appending(path: directoryName, directoryHint: .isDirectory)
            .appending(path: socketName, directoryHint: .notDirectory)
    }

    public static var defaultSocketURL: URL {
        socketURL(home: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
    }
}
