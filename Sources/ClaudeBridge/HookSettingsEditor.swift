import ClaudeProtocol
import Foundation

public enum HookSettingsError: Error, Equatable {
    case notJSON
    case unexpectedShape(String)
}

/// Adds or removes TopNoty's entries in a Claude Code settings document. Everything else,
/// including member order, is left as it was.
public enum HookSettingsEditor {
    static let hooksKey = "hooks"
    static let executableName = "topnoty-hook"

    /// Leaves a correct install where it is: other tools (Orca) append their groups after ours,
    /// and moving ours to the end again would only trade places with them on every run.
    public static func installing(into settings: JSONValue, command: String) throws -> JSONValue {
        if isInstalled(in: settings, command: command) { return settings }
        let cleaned = try removing(from: settings)
        var hooks = cleaned[hooksKey] ?? .object([])
        for event in HookEventName.allCases {
            let groups = hooks[event.rawValue]?.arrayValue ?? []
            hooks = hooks.setting(event.rawValue, to: .array(groups + [group(for: event, command)]))
        }
        return cleaned.setting(hooksKey, to: hooks)
    }

    /// Drops only containers that became empty because TopNoty's handler left them.
    public static func removing(from settings: JSONValue) throws -> JSONValue {
        guard settings.members != nil else { throw HookSettingsError.unexpectedShape("root") }
        guard let hooks = settings[hooksKey] else { return settings }
        guard let events = hooks.members else { throw HookSettingsError.unexpectedShape(hooksKey) }
        var keptEvents: [JSONMember] = []
        for event in events {
            guard let groups = event.value.arrayValue else {
                throw HookSettingsError.unexpectedShape(event.key)
            }
            let keptGroups = groups.compactMap(removingHandlers)
            let emptiedByUs = keptGroups.isEmpty && !groups.isEmpty
            if !emptiedByUs { keptEvents.append(JSONMember(event.key, .array(keptGroups))) }
        }
        if keptEvents.isEmpty, !events.isEmpty { return settings.removing(hooksKey) }
        return settings.setting(hooksKey, to: .object(keptEvents))
    }

    /// Exactly one expected group per event, anywhere in its array, and no other TopNoty
    /// handler (old path, old shape, duplicate) anywhere.
    public static func isInstalled(in settings: JSONValue, command: String) -> Bool {
        guard let hooks = settings[hooksKey] else { return false }
        let eachEventHasOne = HookEventName.allCases.allSatisfy { event in
            let expected = group(for: event, command)
            return (hooks[event.rawValue]?.arrayValue ?? []).filter { $0 == expected }.count == 1
        }
        return eachEventHasOne && topNotyHandlerCount(in: settings) == HookEventName.allCases.count
    }

    static func topNotyHandlerCount(in settings: JSONValue) -> Int {
        let events = settings[hooksKey]?.members ?? []
        return events.reduce(0) { total, event in
            total
                + (event.value.arrayValue ?? []).reduce(0) { count, group in
                    count + (group["hooks"]?.arrayValue ?? []).filter(isTopNotyHandler).count
                }
        }
    }

    public static func containsTopNoty(_ settings: JSONValue) -> Bool {
        guard let events = settings[hooksKey]?.members else { return false }
        return events.contains { event in
            (event.value.arrayValue ?? []).contains { group in
                (group["hooks"]?.arrayValue ?? []).contains(where: isTopNotyHandler)
            }
        }
    }

    /// Single-quoted so a path with spaces (Application Support, app names) stays one word.
    public static func shellCommand(executablePath: String) -> String {
        "'" + executablePath.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func group(for event: HookEventName, _ command: String) -> JSONValue {
        let timeout =
            event == .permissionRequest
            ? ClaudeProtocol.permissionHookTimeoutSeconds : ClaudeProtocol.eventHookTimeoutSeconds
        let handler = JSONValue.object([
            "type": .string("command"),
            "command": .string(command),
            "timeout": .integer(timeout),
        ])
        guard event.usesToolMatcher else { return .object(["hooks": .array([handler])]) }
        return .object(["matcher": .string("*"), "hooks": .array([handler])])
    }

    /// Returns nil when the group held only TopNoty handlers.
    private static func removingHandlers(from group: JSONValue) -> JSONValue? {
        guard let handlers = group["hooks"]?.arrayValue else { return group }
        let kept = handlers.filter { !isTopNotyHandler($0) }
        if kept.count == handlers.count { return group }
        return kept.isEmpty ? nil : group.setting("hooks", to: .array(kept))
    }

    /// Ours only when the whole command is one path whose last element is `topnoty-hook`, so a
    /// user's `my-topnoty-hook.sh` or `topnoty-hook --flag` wrapper is never touched.
    static func isTopNotyHandler(_ handler: JSONValue) -> Bool {
        guard handler["type"]?.stringValue == "command",
            let command = handler["command"]?.stringValue,
            let path = unquotedPath(command)
        else { return false }
        return URL(fileURLWithPath: path).lastPathComponent == executableName
    }

    /// Reverses `shellCommand(executablePath:)`; also accepts a bare path without spaces.
    static func unquotedPath(_ command: String) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 2, trimmed.hasPrefix("'"), trimmed.hasSuffix("'") {
            let inner = String(trimmed.dropFirst().dropLast())
            let escapedQuote = "'\\''"
            guard !inner.replacingOccurrences(of: escapedQuote, with: "").contains("'") else {
                return nil
            }
            return inner.replacingOccurrences(of: escapedQuote, with: "'")
        }
        if trimmed.count >= 2, trimmed.hasPrefix("\""), trimmed.hasSuffix("\"") {
            return String(trimmed.dropFirst().dropLast())
        }
        return trimmed.contains(where: \.isWhitespace) || trimmed.isEmpty ? nil : trimmed
    }
}
