import ClaudeProtocol
import Foundation

/// Input tokens of the main conversation's last API response, counted like statusLine's
/// `context_window.used_percentage`: input + cache creation + cache read.
public struct TranscriptUsage: Sendable, Equatable {
    public let model: String
    public let inputTokens: Int
}

public enum ContextWindow {
    static let standard = 200_000
    static let extended = 1_000_000
    // Models that run with the 1M window by default: https://code.claude.com/docs/en/model-config
    static let extendedModelPrefixes = [
        "claude-fable-", "claude-sonnet-5", "claude-haiku-5-5",
        "claude-opus-4-7", "claude-opus-4-8", "claude-opus-4-9", "claude-opus-5",
    ]

    /// Matches inside the id too, for provider ids such as `us.anthropic.claude-opus-4-8`.
    /// Unknown models get 200K, raised to 1M once the context is already past 200K.
    public static func size(model: String, usedTokens: Int) -> Int {
        let id = model.lowercased()
        if id.hasSuffix("[1m]") || extendedModelPrefixes.contains(where: id.contains) {
            return extended
        }
        return usedTokens > standard ? extended : standard
    }
}

/// Reads only the end of a transcript and never keeps or logs its text.
public enum TranscriptReader {
    public static let tailLimit = 1 << 20
    static let assistantMarker = Data(#""assistant""#.utf8)
    static let compactMarker = Data(#""compact_boundary""#.utf8)

    /// Nil when the path is not a transcript, the file is unreadable, or no usage is found in
    /// the last `tailLimit` bytes, or a compaction came after it.
    public static func lastUsage(path: String) -> TranscriptUsage? {
        guard path.hasPrefix("/"), path.hasSuffix(".jsonl"),
            let handle = FileHandle(forReadingAtPath: path)
        else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(tailLimit) ? size - UInt64(tailLimit) : 0
        guard (try? handle.seek(toOffset: start)) != nil,
            let tail = try? handle.readToEnd()
        else { return nil }
        return lastUsage(inTail: tail, startsMidLine: start > 0)
    }

    static func lastUsage(inTail tail: Data, startsMidLine: Bool) -> TranscriptUsage? {
        var lines = tail.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true)
        if startsMidLine, !lines.isEmpty { lines.removeFirst() }
        for line in lines.reversed() {
            if line.range(of: compactMarker) != nil, isCompactBoundary(line) { return nil }
            guard line.range(of: assistantMarker) != nil else { continue }
            if let usage = usage(in: line) { return usage }
        }
        return nil
    }

    private static func isCompactBoundary(_ line: Data) -> Bool {
        guard let entry = try? JSONValue.parse(line) else { return false }
        return entry["type"]?.stringValue == "system"
            && entry["subtype"]?.stringValue == "compact_boundary"
    }

    private static func usage(in line: Data) -> TranscriptUsage? {
        guard let entry = try? JSONValue.parse(line),
            entry["type"]?.stringValue == "assistant",
            entry["isSidechain"] != .bool(true),
            let message = entry["message"],
            let model = message["model"]?.stringValue, !model.hasPrefix("<"),
            let usage = message["usage"]
        else { return nil }
        let keys = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
        let counts = keys.map { UsageState.integer(usage[$0]) }
        guard counts[0] != nil else { return nil }
        return TranscriptUsage(model: model, inputTokens: counts.reduce(0) { $0 + ($1 ?? 0) })
    }
}
