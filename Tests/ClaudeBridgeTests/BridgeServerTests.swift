import ClaudeProtocol
import Darwin
import Foundation
import Testing

@testable import ClaudeBridge

@Suite struct BridgeServerTests {
    @Test func createsPrivateDirectoryAndSocket() throws {
        let directory = try TemporaryDirectory()
        let server = BridgeServer(socketURL: directory.socketURL) { _ in }
        try server.start()
        defer { server.stop() }
        #expect(
            mode(of: directory.socketURL.deletingLastPathComponent().path(percentEncoded: false))
                == 0o700)
        #expect(mode(of: directory.socketPath) == 0o600)
        #expect(fileType(of: directory.socketPath) == S_IFSOCK)
    }

    @Test func tightensLooseDirectoryMode() throws {
        let directory = try TemporaryDirectory()
        let socketDirectory = directory.socketURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: socketDirectory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755])
        let server = BridgeServer(socketURL: directory.socketURL) { _ in }
        try server.start()
        defer { server.stop() }
        #expect(mode(of: socketDirectory.path(percentEncoded: false)) == 0o700)
    }

    @Test func peerCredentialsReportOwnUID() throws {
        let directory = try TemporaryDirectory()
        let server = BridgeServer(socketURL: directory.socketURL) { _ in }
        try server.start()
        defer { server.stop() }
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        defer { close(descriptor) }
        #expect(UnixSocket.peerUID(descriptor) == geteuid())
    }

    @Test func removesStaleSocketAndRemovesOwnOnStop() throws {
        let directory = try TemporaryDirectory()
        try FileManager.default.createDirectory(
            at: directory.socketURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try leaveDeadSocket(at: directory.socketPath)
        #expect(fileType(of: directory.socketPath) == S_IFSOCK)
        let server = BridgeServer(socketURL: directory.socketURL) { _ in }
        try server.start()
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        close(descriptor)
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: directory.socketPath))
    }

    @Test func refusesSecondInstance() throws {
        let directory = try TemporaryDirectory()
        let first = BridgeServer(socketURL: directory.socketURL) { _ in }
        try first.start()
        defer { first.stop() }
        let second = BridgeServer(socketURL: directory.socketURL) { _ in }
        #expect(throws: BridgeServerError.alreadyRunning) { try second.start() }
    }

    @Test func refusesNonSocketFile() throws {
        let directory = try TemporaryDirectory()
        try FileManager.default.createDirectory(
            at: directory.socketURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("keep me".utf8).write(to: directory.socketURL)
        let server = BridgeServer(socketURL: directory.socketURL) { _ in }
        #expect(throws: BridgeServerError.notASocket(directory.socketPath)) { try server.start() }
        #expect(try Data(contentsOf: directory.socketURL) == Data("keep me".utf8))
    }

    @Test(arguments: [Decision.allow, .deny])
    func permissionRoundTrip(_ decision: Decision) async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = Fixture.data(Fixture.permissionPayload())
        let run = Task.detached { await blocking { client.run(input: input) } }
        let seen = await incoming.wait { !$0.isEmpty }
        guard case .permission(let id, let payload) = try #require(seen.first) else {
            Issue.record("expected permission, got \(seen)")
            return
        }
        #expect(payload == Fixture.permissionPayload())
        server.reply(id: id, decision: decision)
        #expect(await run.value == PermissionOutput.render(decision))
    }

    @Test func releaseClosesWithoutAnswer() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = Fixture.data(Fixture.permissionPayload())
        let run = Task.detached { await blocking { client.run(input: input) } }
        let seen = await incoming.wait { !$0.isEmpty }
        guard case .permission(let id, _) = try #require(seen.first) else { return }
        server.release(id: id)
        #expect(await run.value.isEmpty)
        let after = await incoming.wait(timeout: 0.3) { $0.count > 1 }
        #expect(after.count == 1)
    }

    @Test func hookCancelIsDelivered() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = Fixture.data(Fixture.permissionPayload())
        let run = Task.detached { await blocking { client.run(input: input) } }
        let first = await incoming.wait { !$0.isEmpty }
        guard case .permission(let id, _) = try #require(first.first) else { return }
        client.cancelPending()
        let seen = await incoming.wait { $0.count == 2 }
        #expect(seen.last == .cancelled(id: id))
        #expect(await run.value.isEmpty)
    }

    @Test func hangupBeforeReplyIsCancel() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 0.3)
        let input = Fixture.data(Fixture.permissionPayload())
        #expect(await blocking { client.run(input: input) }.isEmpty)
        let seen = await incoming.wait { $0.count == 2 }
        guard case .permission(let id, _) = try #require(seen.first) else { return }
        #expect(seen.last == .cancelled(id: id))
    }

    @Test func lineSplitAcrossWritesIsReassembled() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        defer { close(descriptor) }
        let payload = Fixture.eventPayload(.userPromptSubmit)
        let line = HookMessage(kind: .event, id: "split", payload: payload).encodedLine()
        let middle = line.count / 2
        UnixSocket.writeAll(descriptor, line.prefix(middle))
        try await Task.sleep(for: .milliseconds(100))
        UnixSocket.writeAll(descriptor, line.dropFirst(middle).dropLast())
        try await Task.sleep(for: .milliseconds(100))
        #expect(incoming.values.isEmpty)
        UnixSocket.writeAll(descriptor, line.suffix(1))
        let seen = await incoming.wait { !$0.isEmpty }
        #expect(seen == [.event(payload: payload)])
    }

    @Test func twoLinesInOneWriteAreDeliveredSeparately() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        defer { close(descriptor) }
        let first = Fixture.eventPayload(.userPromptSubmit)
        let second = Fixture.eventPayload(.stop)
        let both =
            HookMessage(kind: .event, id: "one", payload: first).encodedLine()
            + HookMessage(kind: .event, id: "two", payload: second).encodedLine()
        UnixSocket.writeAll(descriptor, both)
        let seen = await incoming.wait { $0.count >= 2 }
        #expect(seen == [.event(payload: first), .event(payload: second)])
    }

    @Test func eventIsDelivered() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let client = HookClient(socketPath: directory.socketPath)
        let input = Fixture.data(Fixture.eventPayload(.userPromptSubmit))
        #expect(await blocking { client.run(input: input) }.isEmpty)
        let seen = await incoming.wait { !$0.isEmpty }
        #expect(seen == [.event(payload: Fixture.eventPayload(.userPromptSubmit))])
    }

    @Test func garbageLineDropsConnectionQuietly() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL) { incoming.append($0) }
        try server.start()
        defer { server.stop() }
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        defer { close(descriptor) }
        UnixSocket.writeAll(descriptor, Data("{\"v\":1,\"kind\":\"cancel\",\"id\":\"x\"}\n".utf8))
        let reply = await blocking {
            UnixSocket.readLine(descriptor, limit: 64, deadline: Date(timeIntervalSinceNow: 2))
        }
        #expect(reply == nil)
        #expect(incoming.values.isEmpty)
    }

    @Test func silentConnectionIsDropped() async throws {
        let directory = try TemporaryDirectory()
        let server = BridgeServer(socketURL: directory.socketURL, firstLineTimeout: 0.2) { _ in }
        try server.start()
        defer { server.stop() }
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        defer { close(descriptor) }
        let started = Date()
        let reply = await blocking {
            UnixSocket.readLine(
                descriptor, limit: 64,
                deadline: Date(timeIntervalSinceNow: TestTiming.serverHold))
        }
        #expect(reply == nil)
        #expect(Date().timeIntervalSince(started) < 0.2 + TestTiming.noWaitLimit)
    }

    @Test func waitingPermissionOutlivesFirstLineTimeout() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL, firstLineTimeout: 0.2) {
            incoming.append($0)
        }
        try server.start()
        defer { server.stop() }
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = Fixture.data(Fixture.permissionPayload())
        let run = Task.detached { await blocking { client.run(input: input) } }
        let seen = await incoming.wait { !$0.isEmpty }
        guard case .permission(let id, _) = try #require(seen.first) else { return }
        try await Task.sleep(for: .seconds(0.6))
        #expect(incoming.values.count == 1)
        server.reply(id: id, decision: .allow)
        #expect(await run.value == PermissionOutput.render(.allow))
    }

    @Test func oversizedLineDropsConnection() async throws {
        let directory = try TemporaryDirectory()
        let incoming = Recorder<BridgeIncoming>()
        let server = BridgeServer(socketURL: directory.socketURL, firstLineTimeout: 30) {
            incoming.append($0)
        }
        try server.start()
        defer { server.stop() }
        let descriptor = try #require(UnixSocket.connect(path: directory.socketPath))
        defer { close(descriptor) }
        UnixSocket.setSendTimeout(descriptor, seconds: 5)
        let oversized = Data(
            repeating: UInt8(ascii: "a"), count: ClaudeProtocol.maximumMessageBytes + 1024 * 1024)
        let writer = Task.detached { await blocking { UnixSocket.writeAll(descriptor, oversized) } }
        let started = Date()
        let reply = await blocking {
            UnixSocket.readLine(
                descriptor, limit: 64,
                deadline: Date(timeIntervalSinceNow: TestTiming.serverHold))
        }
        #expect(reply == nil)
        // Under the 30s first-line timeout and the read deadline: the size limit cut it off.
        #expect(Date().timeIntervalSince(started) < TestTiming.serverHold - 1)
        #expect(await writer.value == false)
        #expect(incoming.values.isEmpty)
    }

    @Test func socketPathTooLongIsRejected() {
        let longPath = "/tmp/" + String(repeating: "x", count: 200) + "/bridge.sock"
        #expect(throws: UnixSocketError.pathTooLong) { try UnixSocket.makeAddress(path: longPath) }
        #expect(UnixSocket.connect(path: longPath) == nil)
        let directory = NSTemporaryDirectory() + String(repeating: "y", count: 120)
        defer { try? FileManager.default.removeItem(atPath: directory) }
        let server = BridgeServer(socketURL: URL(fileURLWithPath: directory + "/bridge.sock")) {
            _ in
        }
        #expect(throws: UnixSocketError.pathTooLong) { try server.start() }
    }

    private func mode(of path: String) -> mode_t {
        var info = stat()
        lstat(path, &info)
        return info.st_mode & 0o777
    }

    private func fileType(of path: String) -> mode_t {
        var info = stat()
        lstat(path, &info)
        return info.st_mode & S_IFMT
    }

    private func leaveDeadSocket(at path: String) throws {
        var address = try UnixSocket.makeAddress(path: path)
        let descriptor = try UnixSocket.makeStreamSocket()
        _ = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        close(descriptor)
    }
}
