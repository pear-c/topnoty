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
        #expect(result.elapsed < 1)
    }

    @Test func postToolUseWithAppOffExitsAtOnce() async throws {
        let directory = try TemporaryDirectory()
        let input = Fixture.data(Fixture.eventPayload(.postToolUse, tool: "Bash"))
        let result = try await run(input: input, socket: directory.socketPath)
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1)
    }

    @Test func questionExitsZeroSilentlyWithoutWaiting() async throws {
        let directory = try TemporaryDirectory()
        let input = Fixture.data(Fixture.questionPayload())
        let off = try await run(input: input, socket: directory.socketPath)
        #expect(off.status == 0)
        #expect(off.stdout.isEmpty)
        #expect(off.elapsed < 1)
        let server = try FakeServer(path: directory.socketPath)
        server.serveOnce { _, _ in Thread.sleep(forTimeInterval: 3) }
        let on = try await run(input: input, socket: directory.socketPath)
        #expect(on.status == 0)
        #expect(on.stdout.isEmpty)
        #expect(on.elapsed < 1.5)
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
        server.serveOnce { _, _ in Thread.sleep(forTimeInterval: 2) }
        let result = try await run(
            input: Fixture.data(Fixture.permissionPayload()), socket: directory.socketPath,
            extraArguments: ["--wait", "0.3"])
        #expect(result.status == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.elapsed < 1.5)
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
        let status = await blocking {
            process.task.waitUntilExit()
            return process.task.terminationStatus
        }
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
        try task.run()
        return Launched(task: task, stdin: stdin, stdout: stdout)
    }

    private func run(input: Data, socket: String, extraArguments: [String] = []) async throws
        -> Result
    {
        let started = Date()
        let process = try launch(socket: socket, extraArguments: extraArguments)
        try process.stdin.fileHandleForWriting.write(contentsOf: input)
        try process.stdin.fileHandleForWriting.close()
        return await blocking {
            let stdout = process.stdout.fileHandleForReading.readDataToEndOfFile()
            process.task.waitUntilExit()
            return Result(
                status: process.task.terminationStatus, stdout: stdout,
                elapsed: Date().timeIntervalSince(started))
        }
    }
}
