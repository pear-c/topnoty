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

    private struct SettingsFile {
        let value: JSONValue
        let endsWithNewline: Bool
    }

    private func readSettings() throws -> SettingsFile? {
        guard FileManager.default.fileExists(atPath: settingsURL.path(percentEncoded: false)) else {
            return nil
        }
        let data = try Data(contentsOf: settingsURL)
        guard let value = try? JSONValue.parse(data) else { throw HookSettingsError.notJSON }
        return SettingsFile(value: value, endsWithNewline: data.last == UInt8(ascii: "\n"))
    }

    private func write(_ value: JSONValue, replacing current: SettingsFile?, now: Date) throws
        -> HookInstallResult
    {
        if let current, current.value == value { return .unchanged }
        let path = settingsURL.path(percentEncoded: false)
        let backup = try current.map { _ in try makeBackup(now: now) }
        let permissions = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]
        let newline = (current?.endsWithNewline ?? true) ? "\n" : ""
        try FileManager.default.createDirectory(
            at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((value.prettyText() + newline).utf8).write(to: settingsURL, options: .atomic)
        if let permissions {
            try FileManager.default.setAttributes(
                [.posixPermissions: permissions], ofItemAtPath: path)
        }
        return .changed(backup: backup)
    }

    private func makeBackup(now: Date) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = settingsURL.lastPathComponent + ".topnoty-backup-" + formatter.string(from: now)
        let directory = settingsURL.deletingLastPathComponent()
        var candidate = directory.appending(path: base, directoryHint: .notDirectory)
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            candidate = directory.appending(path: "\(base)-\(suffix)", directoryHint: .notDirectory)
            suffix += 1
        }
        try FileManager.default.copyItem(at: settingsURL, to: candidate)
        return candidate
    }
}
