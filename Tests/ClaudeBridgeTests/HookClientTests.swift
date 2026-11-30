import ClaudeProtocol
import Darwin
import Foundation
import Testing

@Suite struct HookClientTests {
    let permission = Fixture.data(Fixture.permissionPayload())

    @Test func noSocketGivesEmptyOutputImmediately() async throws {
        let directory = try TemporaryDirectory()
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = permission
        let started = Date()
        let output = await blocking { client.run(input: input) }
        #expect(output.isEmpty)
        #expect(Date().timeIntervalSince(started) < TestTiming.noWaitLimit)
    }

    @Test(arguments: ["", "garbage", "[1,2]", "{\"hook_event_name\":"])
    func invalidStdinGivesEmptyOutput(_ text: String) async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        let received = Recorder<HookMessage?>()
        server.serveOnce { _, message in received.append(message) }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 1)
        let output = await blocking { client.run(input: Data(text.utf8)) }
        #expect(output.isEmpty)
        #expect(received.values.isEmpty)
        withExtendedLifetime((directory, server)) {}
    }

    @Test func allowReplyPrintsDecision() async throws {
        let output = try await runAgainstServer { descriptor, message in
            guard let message else { return }
            UnixSocket.writeAll(
                descriptor, HookReply(id: message.id, decision: .allow).encodedLine())
        }
        #expect(output == PermissionOutput.render(.allow))
    }

    @Test func denyReplyPrintsDecision() async throws {
        let output = try await runAgainstServer { descriptor, message in
            guard let message else { return }
            UnixSocket.writeAll(
                descriptor, HookReply(id: message.id, decision: .deny).encodedLine())
        }
        #expect(output == PermissionOutput.render(.deny))
    }

    @Test func forwardsStdinUnchanged() async throws {
        let received = Recorder<HookMessage>()
        _ = try await runAgainstServer { _, message in message.map(received.append) }
        let message = try #require(received.values.first)
        #expect(message.kind == .permission)
        #expect(message.payload == Fixture.permissionPayload())
    }

    @Test func wrongIDGivesEmptyOutput() async throws {
        let output = try await runAgainstServer { descriptor, _ in
            UnixSocket.writeAll(descriptor, HookReply(id: "other", decision: .allow).encodedLine())
        }
        #expect(output.isEmpty)
    }

    @Test(arguments: [
        "nonsense\n", "{\"v\":1,\"decision\":\"allow\"}\n",
        "{\"v\":9,\"id\":\"x\",\"decision\":\"allow\"}\n",
    ])
    func malformedReplyGivesEmptyOutput(_ reply: String) async throws {
        let output = try await runAgainstServer { descriptor, _ in
            UnixSocket.writeAll(descriptor, Data(reply.utf8))
        }
        #expect(output.isEmpty)
    }

    @Test func oversizedReplyGivesEmptyOutput() async throws {
        let output = try await runAgainstServer { descriptor, _ in
            UnixSocket.writeAll(descriptor, Data(repeating: UInt8(ascii: "a"), count: 64 * 1024))
        }
        #expect(output.isEmpty)
    }

    @Test func serverHangupGivesEmptyOutput() async throws {
        let output = try await runAgainstServer { _, _ in }
        #expect(output.isEmpty)
    }

    @Test func timeoutGivesEmptyOutput() async throws {
        let started = Date()
        let wait: TimeInterval = 0.3
        let output = try await runAgainstServer(wait: wait) { _, _ in
            Thread.sleep(forTimeInterval: TestTiming.serverHold)
        }
        #expect(output.isEmpty)
        #expect(Date().timeIntervalSince(started) < wait + TestTiming.noWaitLimit)
    }

    @Test func eventIsSentWithoutWaiting() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        let received = Recorder<HookMessage>()
        server.serveOnce { _, message in
            message.map(received.append)
            Thread.sleep(forTimeInterval: TestTiming.serverHold)
        }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = Fixture.data(Fixture.eventPayload(.stop))
        let started = Date()
        let output = await blocking { client.run(input: input) }
        #expect(output.isEmpty)
        #expect(Date().timeIntervalSince(started) < TestTiming.noWaitLimit)
        let message = try #require(await received.wait { !$0.isEmpty }.first)
        #expect(message.kind == .event)
        withExtendedLifetime((directory, server)) {}
    }

    @Test func stalledServerWithFullBacklogGivesEmptyOutputFast() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        let path = directory.socketPath
        let held = await blocking {
            (0..<64).compactMap { _ in UnixSocket.connect(path: path, timeout: 0.2) }
        }
        defer {
            for descriptor in held { close(descriptor) }
        }
        #expect(held.count < 64)
        let client = HookClient(socketPath: path, permissionWait: 30)
        let input = permission
        let started = Date()
        let output = await blocking { client.run(input: input) }
        #expect(output.isEmpty)
        #expect(
            Date().timeIntervalSince(started)
                < UnixSocket.defaultConnectTimeout + TestTiming.noWaitLimit)
        withExtendedLifetime((directory, server)) {}
    }

    @Test func questionIsReportedWithoutWaiting() async throws {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        let received = Recorder<HookMessage>()
        server.serveOnce { descriptor, message in
            guard let message else { return }
            received.append(message)
            Thread.sleep(forTimeInterval: TestTiming.serverHold)
            UnixSocket.writeAll(
                descriptor, HookReply(id: message.id, decision: .allow).encodedLine())
        }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 30)
        let input = Fixture.data(Fixture.questionPayload())
        let started = Date()
        let output = await blocking { client.run(input: input) }
        #expect(output.isEmpty)
        #expect(Date().timeIntervalSince(started) < TestTiming.noWaitLimit)
        let message = try #require(await received.wait { !$0.isEmpty }.first)
        #expect(message.kind == .event)
        #expect(message.payload == Fixture.questionPayload())
        withExtendedLifetime((directory, server)) {}
    }

    @Test func cancelPendingSendsCancelForActiveRequest() async throws {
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
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = permission
        let run = Task.detached { await blocking { client.run(input: input) } }
        _ = await lines.wait { $0.count == 1 }
        client.cancelPending()
        let seen = await lines.wait { $0.count == 2 }
        #expect(seen.count == 2)
        #expect(seen.last?.kind == .cancel)
        #expect(seen.last?.id == seen.first?.id)
        #expect(await run.value.isEmpty)
        withExtendedLifetime((directory, server)) {}
    }

    private func runAgainstServer(
        input: Data? = nil,
        wait: TimeInterval = 5,
        script: @escaping @Sendable (Int32, HookMessage?) -> Void
    ) async throws -> Data {
        let directory = try TemporaryDirectory()
        let server = try FakeServer(path: directory.socketPath)
        server.serveOnce(script: script)
        let client = HookClient(socketPath: directory.socketPath, permissionWait: wait)
        let input = input ?? permission
        let output = await blocking { client.run(input: input) }
        withExtendedLifetime((directory, server)) {}
        return output
    }
}
