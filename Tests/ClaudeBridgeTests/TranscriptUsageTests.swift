import ClaudeProtocol
import Foundation
import Testing
import TopNotyCore

@testable import ClaudeBridge

/// Invented transcript lines in the shape Claude Code writes (one JSON object per line).
enum TranscriptFixture {
    static func assistant(
        model: String = "claude-opus-5-5", input: Int = 10, creation: Int = 2_000,
        read: Int = 40_000, sidechain: Bool = false
    ) -> String {
        JSONValue.object([
            "type": .string("assistant"),
            "isSidechain": .bool(sidechain),
            "message": .object([
                "model": .string(model),
                "role": .string("assistant"),
                "content": .array([.object(["type": .string("text"), "text": .string("hello")])]),
                "usage": .object([
                    "input_tokens": .integer(input),
                    "cache_creation_input_tokens": .integer(creation),
                    "cache_read_input_tokens": .integer(read),
                    "output_tokens": .integer(99),
                ]),
            ]),
        ]).compactText()
    }

    static func user(_ text: String = "a tool result") -> String {
        JSONValue.object([
            "type": .string("user"),
            "message": .object(["role": .string("user"), "content": .string(text)]),
        ]).compactText()
    }

    static let compactBoundary = #"{"type":"system","subtype":"compact_boundary"}"#

    static func data(_ lines: [String]) -> Data {
        Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}

@Suite struct TranscriptUsageTests {
    typealias F = TranscriptFixture

    @Test func lastMainAssistantMessageWins() {
        let tail = F.data([
            F.assistant(input: 1, creation: 1, read: 1), F.user(),
            F.assistant(input: 10, creation: 2_000, read: 40_000),
            F.assistant(model: "claude-haiku-5-5", input: 5, sidechain: true),
            F.assistant(model: "<synthetic>", input: 0, creation: 0, read: 0), F.user(),
        ])
        #expect(
            TranscriptReader.lastUsage(inTail: tail, startsMidLine: false)
                == TranscriptUsage(model: "claude-opus-5-5", inputTokens: 42_010))
    }

    @Test func compactionAfterTheLastResponseMeansUnknown() {
        let tail = F.data([F.assistant(), F.compactBoundary, F.user("summary")])
        #expect(TranscriptReader.lastUsage(inTail: tail, startsMidLine: false) == nil)
        let resumed = F.data([
            F.assistant(), F.compactBoundary, F.assistant(input: 7, creation: 0, read: 0),
        ])
        #expect(TranscriptReader.lastUsage(inTail: resumed, startsMidLine: false)?.inputTokens == 7)
    }

    @Test(arguments: ["", "not json\n{", "{\"type\":\"assistant\"}\n"])
    func unusableTailIsUnknown(_ text: String) {
        #expect(TranscriptReader.lastUsage(inTail: Data(text.utf8), startsMidLine: false) == nil)
    }

    @Test func partialFirstLineOfATailIsSkipped() {
        let full = F.assistant(input: 3, creation: 0, read: 0)
        let cut = String(full.dropFirst(5))
        let tail = Data((cut + "\n" + F.user() + "\n").utf8)
        #expect(TranscriptReader.lastUsage(inTail: tail, startsMidLine: true) == nil)
        #expect(TranscriptReader.lastUsage(inTail: tail, startsMidLine: false) == nil)
    }

    @Test func fileIsReadOnlyFromItsLastMegabyte() throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "session.jsonl")
        let filler = F.user(String(repeating: "x", count: 64 * 1024))
        var lines = [F.assistant(input: 1, creation: 0, read: 0)]
        lines += Array(repeating: filler, count: 20)
        try F.data(lines).write(to: url)
        #expect(TranscriptReader.lastUsage(path: url.path(percentEncoded: false)) == nil)

        try F.data(lines + [F.assistant(input: 9, creation: 0, read: 0)]).write(to: url)
        #expect(TranscriptReader.lastUsage(path: url.path(percentEncoded: false))?.inputTokens == 9)
    }

    @Test(arguments: ["relative/session.jsonl", "/etc/hosts", "/nonexistent/session.jsonl"])
    func onlyAbsoluteJSONLFilesAreRead(_ path: String) {
        #expect(TranscriptReader.lastUsage(path: path) == nil)
    }
}

@MainActor
@Suite struct ClaudeModuleUsageTests {
    let settings: TopNotySettings
    let clock = TestClock()

    init() {
        let defaults = UserDefaults(suiteName: "topnoty-usage-tests-\(UUID().uuidString)")!
        settings = TopNotySettings(defaults: defaults)
    }

    static func event(_ name: HookEventName, session: String = "s1", transcript: String?)
        -> JSONValue
    {
        let payload = Fixture.eventPayload(name, session: session)
        return transcript.map { payload.setting("transcript_path", to: .string($0)) } ?? payload
    }

    @Test func statusPayloadDrivesTheLimitsBlockOnlyWhenLinked() {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        let now = UsageStateTests.start
        module.receive(.status(payload: UsageStateTests.status()))
        #expect(module.limitsBlock(at: now) == .hidden)

        settings.showsUsageLimits = true
        guard case .windows(let rows) = module.limitsBlock(at: now) else {
            Issue.record("linked limits must show")
            return
        }
        #expect(rows.map(\.percent) == [23, 41])

        module.isUsageLinkBroken = true
        #expect(module.limitsBlock(at: now) == .unlinked)
    }

    @Test func stopReadsTheTranscriptAndSessionEndForgetsIt() async {
        let reads = Recorder<String>()
        let module = ClaudeModule(settings: settings, clock: clock.read) { path in
            reads.append(path)
            return TranscriptUsage(model: "claude-opus-4-6", inputTokens: 50_000)
        }
        module.receive(.event(payload: Self.event(.userPromptSubmit, transcript: "/t/a.jsonl")))
        #expect(reads.values.isEmpty)

        module.receive(.event(payload: Self.event(.stop, transcript: "/t/a.jsonl")))
        #expect(await eventually { module.usage.contextPercent(sessionID: "s1") == 25 })
        #expect(reads.values == ["/t/a.jsonl"])

        module.receive(.event(payload: Self.event(.sessionEnd, transcript: "/t/a.jsonl")))
        #expect(module.usage.contextPercent(sessionID: "s1") == nil)
    }

    @Test func eventsWithoutTranscriptPathReadNothing() async {
        let reads = Recorder<String>()
        let module = ClaudeModule(settings: settings, clock: clock.read) { path in
            reads.append(path)
            return nil
        }
        module.receive(.event(payload: Self.event(.postToolUse, transcript: nil)))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(reads.values.isEmpty)
        #expect(module.usage.contextPercent(sessionID: "s1") == nil)
    }
}
