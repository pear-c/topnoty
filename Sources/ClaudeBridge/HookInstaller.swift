import ClaudeProtocol
import Foundation

public enum HookInstallStatus: Sendable, Equatable {
    case notInstalled
    case installed
    /// TopNoty entries exist but differ (moved app, older version).
    case outdated
}

public enum HookInstallResult: Sendable, Equatable {
    case unchanged
    case changed(backup: URL?)
}

/// Edits one Claude Code settings file given by the caller. Before any change it copies the
/// file next to itself; a run that would change nothing writes nothing.
public struct HookInstaller: Sendable {
    public let settingsURL: URL
    public let command: String

    public init(settingsURL: URL, hookExecutablePath: String) {
        self.settingsURL = settingsURL
        self.command = HookSettingsEditor.shellCommand(executablePath: hookExecutablePath)
    }

    public static func userSettingsURL(home: URL) -> URL {
        home.appending(path: ".claude/settings.json", directoryHint: .notDirectory)
    }

    public func status() throws -> HookInstallStatus {
        guard let current = try readSettings()?.value else { return .notInstalled }
        if HookSettingsEditor.isInstalled(in: current, command: command) {
            let reinstalled = try HookSettingsEditor.installing(into: current, command: command)
            return reinstalled == current ? .installed : .outdated
        }
        return HookSettingsEditor.containsTopNoty(current) ? .outdated : .notInstalled
    }

    @discardableResult
    public func install(now: Date = Date()) throws -> HookInstallResult {
        let current = try readSettings()
        let updated = try HookSettingsEditor.installing(
            into: current?.value ?? .object([]), command: command)
        return try write(updated, replacing: current, now: now)
    }

    @discardableResult
    public func uninstall(now: Date = Date()) throws -> HookInstallResult {
        guard let current = try readSettings() else { return .unchanged }
        let updated = try HookSettingsEditor.removing(from: current.value)
        return try write(updated, replacing: current, now: now)
    }

    private func readSettings() throws -> SettingsFile.Snapshot? {
        try SettingsFile(url: settingsURL).read()
    }

    private func write(_ value: JSONValue, replacing current: SettingsFile.Snapshot?, now: Date)
        throws -> HookInstallResult
    {
        try SettingsFile(url: settingsURL).write(value, replacing: current, now: now)
    }
}
