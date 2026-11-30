import ClaudeProtocol
import Darwin
import Foundation
import Testing

/// `topnoty-hook statusline` as Claude Code runs it: the wrapped command's stdout and exit code
/// are the contract, and the report to the app must never change them.
@Suite struct StatusLineBinaryTests {
    struct Result {
        let status: Int32?
        let stdout: Data
        let elapsed: TimeInterval
    }

    /// Invented values in the documented statusLine shape.
    static let payload = JSONValue.object([
        "session_id": .string("s1"),
        "transcript_path": .string("/tmp/not-sent.jsonl"),
        "cwd": .string("/Users/me/secret-project"),
        "model": .object(["id": .string("claude-opus-5-5"), "display_name": .string("Opus")]),
        "cost": .object(["total_cost_usd": .number("0.5")]),
        "context_window": .object([
            "total_input_tokens": .number("15500"),
            "context_window_size": .number("200000"),
            "used_percentage": .number("8"),
        ]),
        "rate_limits": .object([
            "five_hour": .object([
                "used_percentage": .number("23.5"), "resets_at": .number("1738425600"),
            ]),
            "seven_day": .object([
                "used_percentage": .number("41.2"), "resets_at": .number("1738857600"),
            ]),
        ]),
    ])

    static var input: Data { Fixture.data(payload) }

    @Test func wrappedCommandSeesTheSameStdinAndItsStdoutComesBack() async throws {
        let directory = try TemporaryDirectory()
        let result = try await run(original: "cat", socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout == Self.input)
        #expect(result.elapsed < TestTiming.noWaitLimit)
    }

    @Test func exitCodeAndOutputPassThrough() async throws {
        let directory = try TemporaryDirectory()
        let result = try await run(
            original: "cat >/dev/null; printf 'line one\\nline two'; exit 3",
            socket: directory.socketPath)
        #expect(result.status == 3)
        #expect(result.stdout == Data("line one\nline two".utf8))
    }

    @Test func noWrappedCommandPrintsNothing() async throws {
        let directory = try TemporaryDirectory()
        let result = try await run(original: nil, socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < TestTiming.noWaitLimit)
    }

    @Test func undecodableArgumentPrintsNothing() async throws {
        let directory = try TemporaryDirectory()
        let result = try await run(
            arguments: [StatusLine.subcommand, "!!!"], socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
    }

    @Test func appReceivesOnlyTrimmedPayloadAndOutputIsUnchanged() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        let seen = Recorder<HookMessage>()
        server.serveOnce { _, message in message.map(seen.append) }

        let result = try await run(original: "cat", socket: directory.socketPath)

        #expect(result.stdout == Self.input)
        let message = try #require(await seen.wait { !$0.isEmpty }.first)
        #expect(message.kind == .status)
        let payload = try #require(message.payload)
        #expect(payload["session_id"] == .string("s1"))
        #expect(payload["rate_limits"]?["five_hour"]?["used_percentage"] == .number("23.5"))
        #expect(payload["context_window"]?["used_percentage"] == .number("8"))
        #expect(payload["transcript_path"] == nil)
        #expect(payload["cwd"] == nil)
        #expect(payload["cost"] == nil)
        withExtendedLifetime(server) {}
    }

    @Test func silentAppDoesNotDelayTheWrappedCommand() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        server.serveOnce { _, _ in Thread.sleep(forTimeInterval: TestTiming.serverHold) }
        let result = try await run(original: "cat", socket: directory.socketPath)
        #expect(result.stdout == Self.input)
        #expect(result.elapsed < TestTiming.noWaitLimit)
        withExtendedLifetime(server) {}
    }

    @Test func sigtermReachesTheWrappedCommand() async throws {
        let directory = try TemporaryDirectory()
        let pidFile = directory.url.appending(path: "child.pid").path(percentEncoded: false)
        let process = try launch(
            arguments: [
                StatusLine.subcommand,
                StatusLine.encode(command: "echo $$ > '\(pidFile)'; exec sleep 30"),
            ],
            socket: directory.socketPath)
        try process.stdin.fileHandleForWriting.write(contentsOf: Self.input)
        try process.stdin.fileHandleForWriting.close()
        let childID = try #require(await waitForPID(at: pidFile))

        process.task.terminate()

        let status = await blocking { process.waitForExit() }
        #expect(status == 128 + SIGTERM)
        #expect(await blocking { Self.waitUntilGone(childID) }, "wrapped command still running")
    }

    // MARK: - Running the binary

    private struct Launched: @unchecked Sendable {
        let task: Process
        let stdin: Pipe
        let stdout: Pipe
        let exited: DispatchSemaphore

        func waitForExit() -> Int32? {
            guard exited.wait(timeout: .now() + HookBinaryTests.exitLimit) == .success else {
                task.terminate()
                return nil
            }
            return task.terminationStatus
        }
    }

    private func launch(arguments: [String], socket: String) throws -> Launched {
        let executable = try #require(HookBinaryTests.executableURL, "build topnoty-hook first")
        let task = Process()
        task.executableURL = executable
        task.arguments = arguments + ["--socket", socket]
        let stdin = Pipe()
        let stdout = Pipe()
        task.standardInput = stdin
        task.standardOutput = stdout
        task.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in exited.signal() }
        try task.run()
        return Launched(task: task, stdin: stdin, stdout: stdout, exited: exited)
    }

    private func run(original: String?, socket: String) async throws -> Result {
        let arguments =
            [StatusLine.subcommand] + (original.map { [StatusLine.encode(command: $0)] } ?? [])
        return try await run(arguments: arguments, socket: socket)
    }

    private func run(arguments: [String], socket: String) async throws -> Result {
        let started = Date()
        let process = try launch(arguments: arguments, socket: socket)
        try process.stdin.fileHandleForWriting.write(contentsOf: Self.input)
        try process.stdin.fileHandleForWriting.close()
        let result = await blocking {
            // Drain while running: a wrapped `cat` echoes the whole input back.
            let stdout = process.stdout.fileHandleForReading.readDataToEndOfFile()
            let status = process.waitForExit()
            return Result(
                status: status, stdout: stdout, elapsed: Date().timeIntervalSince(started))
        }
        if result.status == nil {
            Issue.record(
                "topnoty-hook statusline did not exit within \(HookBinaryTests.exitLimit)s")
        }
        return result
    }

    private func waitForPID(at path: String) async -> pid_t? {
        let deadline = Date(timeIntervalSinceNow: TestTiming.noWaitLimit)
        while Date() < deadline {
            if let text = try? String(contentsOfFile: path, encoding: .utf8),
                let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
            {
                return pid
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    private static func waitUntilGone(_ pid: pid_t) -> Bool {
        let deadline = Date(timeIntervalSinceNow: TestTiming.noWaitLimit)
        while Date() < deadline {
            if kill(pid, 0) != 0 { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return false
    }
}
