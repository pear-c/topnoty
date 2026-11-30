import ClaudeProtocol
import Darwin
import Foundation
import Testing

/// Runs the built `topnoty-hook` executable: exit code and stdout are the contract with
/// Claude Code.
@Suite struct HookBinaryTests {
    struct Result {
        let status: Int32
        let stdout: Data
        let elapsed: TimeInterval
    }

    static var executableURL: URL? {
        let productsDirectory = Bundle.allBundles
            .first { $0.bundlePath.hasSuffix(".xctest") }?
            .bundleURL.deletingLastPathComponent()
        let fallback = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: ".build/debug", directoryHint: .isDirectory)
        return [productsDirectory, fallback].compactMap { $0 }
            .map { $0.appending(path: "topnoty-hook", directoryHint: .notDirectory) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) }
    }

    @Test func appNotRunningExitsZeroSilentlyAndFast() async throws {
        let directory = try TemporaryDirectory()
        let result = try await run(
            input: Fixture.data(Fixture.permissionPayload()), socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < TestTiming.noWaitLimit)
    }

    @Test func postToolUseWithAppOffExitsAtOnce() async throws {
        let directory = try TemporaryDirectory()
        let input = Fixture.data(Fixture.eventPayload(.postToolUse, tool: "Bash"))
        let result = try await run(input: input, socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < TestTiming.noWaitLimit)
    }

    @Test func questionExitsZeroSilentlyWithoutWaiting() async throws {
        let directory = try TemporaryDirectory()
        let input = Fixture.data(Fixture.questionPayload())
        let off = try await run(input: input, socket: directory.socketPath)
        #expect(off.status == 0)
        #expect(off.stdout.isEmpty)
        #expect(off.elapsed < TestTiming.noWaitLimit)
        let server = try FakeServer(path: directory.socketPath)
        server.serveOnce { _, _ in Thread.sleep(forTimeInterval: TestTiming.serverHold) }
        let on = try await run(input: input, socket: directory.socketPath)
        #expect(on.status == 0)
        #expect(on.stdout.isEmpty)
        #expect(on.elapsed < TestTiming.noWaitLimit)
        withExtendedLifetime(server) {}
    }

    @Test(arguments: ["", "not json", "[]"])
    func badStdinExitsZeroSilently(_ text: String) async throws {
        let directory = try TemporaryDirectory()
        let result = try await run(input: Data(text.utf8), socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
    }

    @Test func timeoutExitsZeroSilently() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        server.serveOnce { _, _ in Thread.sleep(forTimeInterval: TestTiming.serverHold) }
        let wait: TimeInterval = 0.3
        let result = try await run(
            input: Fixture.data(Fixture.permissionPayload()), socket: directory.socketPath,
            extraArguments: ["--wait", String(wait)])
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < wait + TestTiming.noWaitLimit)
        withExtendedLifetime(server) {}
    }

    @Test func allowReplyIsPrinted() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        server.serveOnce { descriptor, message in
            guard let message else { return }
            UnixSocket.writeAll(
                descriptor, HookReply(id: message.id, decision: .allow).encodedLine())
        }
        let result = try await run(
            input: Fixture.data(Fixture.permissionPayload()), socket: directory.socketPath)
        #expect(result.status == 0)
        let output = try JSONValue.parse(result.stdout)
        #expect(output["hookSpecificOutput"]?["hookEventName"] == .string("PermissionRequest"))
        #expect(output["hookSpecificOutput"]?["decision"]?["behavior"] == .string("allow"))
        withExtendedLifetime(server) {}
    }

    @Test func sigtermSendsCancelAndExitsZeroSilently() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        let lines = Recorder<HookMessage>()
        server.serveOnce { descriptor, message in
            guard let message else { return }
            lines.append(message)
            let next = UnixSocket.readLine(
                descriptor, limit: 4096, deadline: Date(timeIntervalSinceNow: 5))
            next.flatMap { try? HookMessage.decode(line: $0) }.map(lines.append)
        }
        let process = try launch(socket: directory.socketPath, extraArguments: [])
        try process.stdin.fileHandleForWriting.write(
            contentsOf: Fixture.data(Fixture.permissionPayload()))
        try process.stdin.fileHandleForWriting.close()
        _ = await lines.wait { $0.count == 1 }
        process.task.terminate()
        let seen = await lines.wait { $0.count == 2 }
        let status = await blocking { process.waitForExit() }
        #expect(seen.last?.kind == .cancel)
        #expect(status == 0)
        #expect(process.task.terminationReason == .exit)
        #expect(process.stdout.fileHandleForReading.readDataToEndOfFile().isEmpty)
        withExtendedLifetime(server) {}
    }

    private struct Launched: @unchecked Sendable {
        let task: Process
        let stdin: Pipe
        let stdout: Pipe
        let exited: DispatchSemaphore

        /// `waitUntilExit()` hung forever off the main thread once the child had already been
        /// reaped (seen 1 in 5 runs), so exit is awaited through `terminationHandler` instead.
        func waitForExit() -> Int32 {
            exited.wait()
            return task.terminationStatus
        }
    }

    private static func startWithExitSignal(_ task: Process) throws -> DispatchSemaphore {
        let exited = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in exited.signal() }
        try task.run()
        return exited
    }

    private func launch(socket: String, extraArguments: [String]) throws -> Launched {
        let executable = try #require(Self.executableURL, "build topnoty-hook first")
        let task = Process()
        task.executableURL = executable
        task.arguments = ["--socket", socket] + extraArguments
        let stdin = Pipe()
        let stdout = Pipe()
        task.standardInput = stdin
        task.standardOutput = stdout
        task.standardError = FileHandle.nullDevice
        let exited = try Self.startWithExitSignal(task)
        return Launched(task: task, stdin: stdin, stdout: stdout, exited: exited)
    }

    /// Pays the first-launch cost of a freshly linked binary once, outside any measurement.
    private static let warmUp: Void = {
        guard let executable = executableURL else { return }
        let task = Process()
        task.executableURL = executable
        task.arguments = ["--socket", "/nonexistent/topnoty-warmup.sock"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        guard let exited = try? startWithExitSignal(task) else { return }
        exited.wait()
    }()

    private func run(input: Data, socket: String, extraArguments: [String] = []) async throws
        -> Result
    {
        await blocking { Self.warmUp }
        let started = Date()
        let process = try launch(socket: socket, extraArguments: extraArguments)
        try process.stdin.fileHandleForWriting.write(contentsOf: input)
        try process.stdin.fileHandleForWriting.close()
        return await blocking {
            let stdout = process.stdout.fileHandleForReading.readDataToEndOfFile()
            let status = process.waitForExit()
            return Result(
                status: status, stdout: stdout,
                elapsed: Date().timeIntervalSince(started))
        }
    }
}
