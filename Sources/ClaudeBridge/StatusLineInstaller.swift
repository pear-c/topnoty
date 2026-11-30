import ClaudeProtocol
import Foundation

public enum StatusLineLink: Sendable, Equatable {
    case notLinked
    case linked
    /// Our wrapper, but pointing at another `topnoty-hook` (the app moved).
    case outdated
}

/// Wraps and unwraps `statusLine.command` in a Claude Code settings document. The wrapped
/// command travels inside the wrapper itself, so unwrapping needs nothing but the settings.
public enum StatusLineSettingsEditor {
    static let key = "statusLine"
    static let commandKey = "command"

    struct Wrapper: Equatable {
        let executablePath: String
        /// Nil when there was no statusLine before wrapping.
        let original: String?
    }

    public static func wrapping(_ settings: JSONValue, executablePath: String) throws -> JSONValue {
        let base = try unwrapping(settings)
        guard let current = base[key] else {
            let line = JSONValue.object([
                "type": .string("command"),
                commandKey: .string(command(executablePath: executablePath, original: nil)),
            ])
            return base.setting(key, to: line)
        }
        guard let original = current[commandKey]?.stringValue else {
            throw HookSettingsError.unexpectedShape(key)
        }
        let wrapped = command(executablePath: executablePath, original: original)
        return base.setting(key, to: current.setting(commandKey, to: .string(wrapped)))
    }

    /// Puts back exactly what `wrapping` replaced; anything that is not our wrapper stays.
    public static func unwrapping(_ settings: JSONValue) throws -> JSONValue {
        guard settings.members != nil else { throw HookSettingsError.unexpectedShape("root") }
        guard let current = settings[key], let wrapper = wrapper(in: current) else {
            return settings
        }
        guard let original = wrapper.original else { return settings.removing(key) }
        return settings.setting(key, to: current.setting(commandKey, to: .string(original)))
    }

    public static func link(in settings: JSONValue, executablePath: String) -> StatusLineLink {
        guard let wrapper = settings[key].flatMap(wrapper(in:)) else { return .notLinked }
        return wrapper.executablePath == executablePath ? .linked : .outdated
    }

    /// The command our wrapper runs, for display; nil when not wrapped or nothing was wrapped.
    public static func wrappedCommand(in settings: JSONValue) -> String? {
        settings[key].flatMap(wrapper(in:))?.original
    }

    static func command(executablePath: String, original: String?) -> String {
        let base =
            HookSettingsEditor.shellCommand(executablePath: executablePath) + " "
            + StatusLine.subcommand
        return original.map { base + " " + StatusLine.encode(command: $0) } ?? base
    }

    static func wrapper(in statusLine: JSONValue) -> Wrapper? {
        guard let command = statusLine[commandKey]?.stringValue else { return nil }
        var head = command.trimmingCharacters(in: .whitespaces)
        var original: String?
        let marker = " " + StatusLine.subcommand
        if !head.hasSuffix(marker) {
            guard let space = head.lastIndex(of: " "),
                let decoded = StatusLine.decode(argument: String(head[head.index(after: space)...]))
            else { return nil }
            original = decoded
            head = String(head[..<space])
        }
        guard head.hasSuffix(marker),
            let path = HookSettingsEditor.unquotedPath(String(head.dropLast(marker.count))),
            URL(fileURLWithPath: path).lastPathComponent == HookSettingsEditor.executableName
        else { return nil }
        return Wrapper(executablePath: path, original: original)
    }
}

/// Edits the `statusLine` of one settings file given by the caller, with the same backup and
/// write rules as `HookInstaller`.
public struct StatusLineInstaller: Sendable {
    public let settingsURL: URL
    public let executablePath: String

    public init(settingsURL: URL, hookExecutablePath: String) {
        self.settingsURL = settingsURL
        self.executablePath = hookExecutablePath
    }

    private var file: SettingsFile { SettingsFile(url: settingsURL) }

    public func status() throws -> StatusLineLink {
        guard let current = try file.read() else { return .notLinked }
        return StatusLineSettingsEditor.link(in: current.value, executablePath: executablePath)
    }

    public func wrappedCommand() throws -> String? {
        try file.read().flatMap { StatusLineSettingsEditor.wrappedCommand(in: $0.value) }
    }

    @discardableResult
    public func link(now: Date = Date()) throws -> HookInstallResult {
        let current = try file.read()
        let updated = try StatusLineSettingsEditor.wrapping(
            current?.value ?? .object([]), executablePath: executablePath)
        return try file.write(updated, replacing: current, now: now)
    }

    @discardableResult
    public func unlink(now: Date = Date()) throws -> HookInstallResult {
        guard let current = try file.read() else { return .unchanged }
        let updated = try StatusLineSettingsEditor.unwrapping(current.value)
        return try file.write(updated, replacing: current, now: now)
    }
}
