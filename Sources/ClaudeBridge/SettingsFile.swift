import ClaudeProtocol
import Foundation

/// One Claude Code settings file, read and written the way every TopNoty installer does: copy
/// the file next to itself before a change, keep its permissions and trailing newline, and
/// write nothing when the content would not change.
struct SettingsFile: Sendable {
    struct Snapshot {
        let value: JSONValue
        let endsWithNewline: Bool
    }

    let url: URL

    func read() throws -> Snapshot? {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return nil
        }
        let data = try Data(contentsOf: url)
        guard let value = try? JSONValue.parse(data) else { throw HookSettingsError.notJSON }
        return Snapshot(value: value, endsWithNewline: data.last == UInt8(ascii: "\n"))
    }

    func write(_ value: JSONValue, replacing current: Snapshot?, now: Date) throws
        -> HookInstallResult
    {
        if let current, current.value == value { return .unchanged }
        let path = url.path(percentEncoded: false)
        let backup = try current.map { _ in try makeBackup(now: now) }
        let permissions = try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]
        let newline = (current?.endsWithNewline ?? true) ? "\n" : ""
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((value.prettyText() + newline).utf8).write(to: url, options: .atomic)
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
        let base = url.lastPathComponent + ".topnoty-backup-" + formatter.string(from: now)
        let directory = url.deletingLastPathComponent()
        var candidate = directory.appending(path: base, directoryHint: .notDirectory)
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            candidate = directory.appending(path: "\(base)-\(suffix)", directoryHint: .notDirectory)
            suffix += 1
        }
        try FileManager.default.copyItem(at: url, to: candidate)
        return candidate
    }
}
