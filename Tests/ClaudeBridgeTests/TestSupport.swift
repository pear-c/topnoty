import ClaudeProtocol
import Darwin
import Foundation
import Testing

@testable import ClaudeBridge

/// Short unique directory under the system temp dir; socket paths must fit in 104 bytes.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appending(path: "tn-" + UUID().uuidString.prefix(8), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    var socketURL: URL { url.appending(path: "b/bridge.sock", directoryHint: .notDirectory) }
    var socketPath: String { socketURL.path(percentEncoded: false) }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

/// Wall-clock bounds for «does not wait» checks. They prove the hook skips a 300s wait, not
/// how fast a process starts: a freshly linked binary's first launch took 1.4s on a busy Mac.
enum TestTiming {
    static let noWaitLimit: TimeInterval = 5
    /// Fake servers hold the line far past `noWaitLimit`, so finishing earlier means no wait.
    static let serverHold: TimeInterval = 20
}

/// Polls until `condition` holds; for timers that fire «about» a delay later on a busy machine.
@MainActor
func eventually(
    timeout: TimeInterval = TestTiming.noWaitLimit, _ condition: () -> Bool
) async -> Bool {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while !condition() {
        guard Date() < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}

/// Runs blocking socket code off the cooperative pool.
func blocking<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(returning: work()) }
    }
}

/// Minimal raw server: accepts one connection and hands it to `script`.
final class FakeServer: @unchecked Sendable {
    let path: String
    private let listenDescriptor: Int32

    init(path: String) throws {
        self.path = path
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true)
        var address = try UnixSocket.makeAddress(path: path)
        listenDescriptor = try UnixSocket.makeStreamSocket()
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listenDescriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, Darwin.listen(listenDescriptor, 4) == 0 else {
            throw UnixSocketError.system("bind", errno)
        }
    }

    /// Accepts one client, reads its first line, then lets `script` respond.
    func serveOnce(script: @escaping @Sendable (Int32, HookMessage?) -> Void) {
        let listenDescriptor = listenDescriptor
        DispatchQueue.global().async {
            let descriptor = Darwin.accept(listenDescriptor, nil, nil)
            guard descriptor >= 0 else { return }
            let line = UnixSocket.readLine(
                descriptor, limit: ClaudeProtocol.maximumMessageBytes,
                deadline: Date(timeIntervalSinceNow: 5))
            script(descriptor, line.flatMap { try? HookMessage.decode(line: $0) })
            Darwin.close(descriptor)
        }
    }

    deinit {
        Darwin.close(listenDescriptor)
        unlink(path)
    }
}

/// Thread-safe collector for values seen on background threads.
final class Recorder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []

    func append(_ value: Value) {
        lock.lock()
        stored.append(value)
        lock.unlock()
    }

    var values: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    /// Polls until `predicate` holds or the timeout passes.
    func wait(timeout: TimeInterval = 5, until predicate: ([Value]) -> Bool) async -> [Value] {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while Date() < deadline {
            let current = values
            if predicate(current) { return current }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return values
    }
}

enum Fixture {
    static func permissionPayload(
        session: String = "s1",
        tool: String = "Bash",
        input: JSONValue = .object(["command": .string("swift build -c release")]),
        cwd: String = "/Users/me/Developer/topnoty"
    ) -> JSONValue {
        .object([
            "session_id": .string(session),
            "cwd": .string(cwd),
            "hook_event_name": .string("PermissionRequest"),
            "tool_name": .string(tool),
            "tool_input": input,
        ])
    }

    static func eventPayload(
        _ name: HookEventName,
        session: String = "s1",
        tool: String? = nil,
        input: JSONValue? = nil,
        cwd: String = "/Users/me/Developer/topnoty"
    ) -> JSONValue {
        var members = [
            JSONMember("session_id", .string(session)),
            JSONMember("cwd", .string(cwd)),
            JSONMember("hook_event_name", .string(name.rawValue)),
        ]
        if let tool { members.append(JSONMember("tool_name", .string(tool))) }
        if let input { members.append(JSONMember("tool_input", input)) }
        return .object(members)
    }

    /// Same shape as a captured AskUserQuestion input (2026-11-30, v2.1.332), invented text.
    static let questions = JSONValue.array([
        .object([
            "question": .string("Which fruit\nshould we pack?"),
            "header": .string("Fruit"),
            "options": .array(
                ["Apple", "Banana", "Cherry", "Durian", "Elderberry"].map {
                    .object(["label": .string($0), "description": .string("about \($0)")])
                }),
            "multiSelect": .bool(false),
        ]),
        .object([
            "question": .string("Bring a hat?"),
            "header": .string("Hat"),
            "options": .array([.object(["label": .string("Yes"), "description": .string("y")])]),
            "multiSelect": .bool(false),
        ]),
    ])

    static func questionPayload(
        session: String = "s1", input: JSONValue = .object(["questions": questions]),
        event: HookEventName = .permissionRequest
    ) -> JSONValue {
        eventPayload(event, session: session, tool: "AskUserQuestion", input: input)
    }

    /// PostToolUse repeats the questions and adds the answers.
    static func answeredQuestionPayload(session: String = "s1", toolUseID: String? = nil)
        -> JSONValue
    {
        let input = JSONValue.object([
            "questions": questions,
            "answers": .object(["Which fruit\nshould we pack?": .string("Apple")]),
            "annotations": .object([]),
        ])
        let base = questionPayload(session: session, input: input, event: .postToolUse)
        return toolUseID.map { base.setting("tool_use_id", to: .string($0)) } ?? base
    }

    static func data(_ value: JSONValue) -> Data {
        Data(value.compactText().utf8)
    }

    static func event(
        _ name: HookEventName, session: String = "s1", tool: String? = nil, input: JSONValue? = nil
    )
        -> HookEvent
    {
        HookPayload.event(payload: eventPayload(name, session: session, tool: tool, input: input))!
    }

    static func request(
        id: String, session: String = "s1", tool: String = "Bash", command: String = "ls",
        at date: Date = Date(timeIntervalSinceReferenceDate: 0)
    ) -> ApprovalRequest {
        HookPayload.approvalRequest(
            id: id,
            payload: permissionPayload(
                session: session, tool: tool, input: .object(["command": .string(command)])),
            now: date
        )!
    }
}

/// Manually advanced clock for `ClaudeModule`.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    var read: @Sendable () -> Date { { [self] in current } }

    var current: Date {
        lock.lock()
        defer { lock.unlock() }
        return now
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        now = now.addingTimeInterval(seconds)
        lock.unlock()
    }
}
