import Foundation

/// The `statusLine` wrapper: `topnoty-hook statusline [<original command, base64url>]`.
public enum StatusLine {
    public static let subcommand = "statusline"

    /// base64url without padding, so the argument needs no quoting in any shell.
    public static func encode(command: String) -> String {
        Data(command.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(argument: String) -> String? {
        guard !argument.isEmpty,
            argument.allSatisfy({
                $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
            })
        else { return nil }
        var base64 = argument.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Only what the notch shows. Paths, cwd, cost and workspace never leave the hook.
    public static func trimmed(_ payload: JSONValue) -> JSONValue? {
        guard payload.members != nil, let sessionID = payload["session_id"]?.stringValue else {
            return nil
        }
        var fields = [JSONMember("session_id", .string(sessionID))]
        if let model = payload["model"]?["id"], model.stringValue != nil {
            fields.append(JSONMember("model", .object(["id": model])))
        }
        if let context = picking(
            payload["context_window"],
            keys: ["used_percentage", "context_window_size", "total_input_tokens"])
        {
            fields.append(JSONMember("context_window", context))
        }
        let windows = ["five_hour", "seven_day"].compactMap { name in
            picking(payload["rate_limits"]?[name], keys: ["used_percentage", "resets_at"])
                .map { JSONMember(name, $0) }
        }
        if !windows.isEmpty { fields.append(JSONMember("rate_limits", .object(windows))) }
        return .object(fields)
    }

    private static func picking(_ value: JSONValue?, keys: [String]) -> JSONValue? {
        guard let value else { return nil }
        let kept = keys.compactMap { key -> JSONMember? in
            guard let field = value[key], case .number = field else { return nil }
            return JSONMember(key, field)
        }
        return kept.isEmpty ? nil : .object(kept)
    }
}
