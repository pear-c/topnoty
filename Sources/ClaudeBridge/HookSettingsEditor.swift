import ClaudeProtocol

public enum HookSettingsError: Error, Equatable {
    case notJSON
    case unexpectedShape(String)
}

/// Adds or removes TopNoty's entries in a Claude Code settings document. Everything else,
/// including member order, is left as it was.
public enum HookSettingsEditor {
    static let hooksKey = "hooks"
    static let marker = "topnoty-hook"

    public static func installing(into settings: JSONValue, command: String) throws -> JSONValue {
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

    public static func isInstalled(in settings: JSONValue, command: String) -> Bool {
        guard let hooks = settings[hooksKey] else { return false }
        return HookEventName.allCases.allSatisfy { event in
            (hooks[event.rawValue]?.arrayValue ?? []).contains(group(for: event, command))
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

    private static func isTopNotyHandler(_ handler: JSONValue) -> Bool {
        handler["type"]?.stringValue == "command"
            && handler["command"]?.stringValue?.contains(marker) == true
    }
}
