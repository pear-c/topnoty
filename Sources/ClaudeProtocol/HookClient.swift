import Darwin
import Foundation

/// Everything `topnoty-hook` does, minus process setup. Every failure ends in empty output so
/// Claude Code falls back to its own prompt.
public final class HookClient: @unchecked Sendable {
    static let sendTimeoutSeconds = 5
    private let socketPath: String
    private let permissionWait: TimeInterval
    private let lock = NSLock()
    private var activeDescriptor: Int32?
    private var activeID: String?

    public init(
        socketPath: String,
        permissionWait: TimeInterval = ClaudeProtocol.permissionWaitSeconds
    ) {
        self.socketPath = socketPath
        self.permissionWait = permissionWait
    }

    /// Returns the bytes to print on stdout (empty for pass).
    public func run(input: Data) -> Data {
        guard input.count <= ClaudeProtocol.maximumMessageBytes,
            let message = Self.message(from: input)
        else { return Data() }
        guard let descriptor = UnixSocket.connect(path: socketPath) else { return Data() }
        defer { finish(descriptor) }
        guard UnixSocket.isPeerSameUser(descriptor) else { return Data() }
        UnixSocket.setSendTimeout(descriptor, seconds: Self.sendTimeoutSeconds)
        guard UnixSocket.writeAll(descriptor, message.encodedLine()),
            message.kind == .permission
        else { return Data() }
        setActive(descriptor: descriptor, id: message.id)
        return awaitDecision(descriptor: descriptor, id: message.id)
    }

    /// Called from the SIGTERM handler: tells the app the request is gone. Best effort.
    public func cancelPending() {
        lock.lock()
        defer { lock.unlock() }
        guard let descriptor = activeDescriptor, let id = activeID else { return }
        UnixSocket.writeAll(
            descriptor, HookMessage(kind: .cancel, id: id, payload: nil).encodedLine())
    }

    static func message(from input: Data) -> HookMessage? {
        guard let payload = try? JSONValue.parse(input), payload.members != nil else { return nil }
        let isPermission =
            payload["hook_event_name"]?.stringValue == HookEventName.permissionRequest.rawValue
            && !ClaudeProtocol.isQuestionTool(payload["tool_name"]?.stringValue)
        return HookMessage(
            kind: isPermission ? .permission : .event,
            id: UUID().uuidString.lowercased(),
            payload: payload
        )
    }

    private func awaitDecision(descriptor: Int32, id: String) -> Data {
        let deadline = Date(timeIntervalSinceNow: permissionWait)
        guard
            let line = UnixSocket.readLine(
                descriptor, limit: ClaudeProtocol.maximumReplyBytes, deadline: deadline),
            let reply = try? HookReply.decode(line: line),
            reply.id == id
        else { return Data() }
        return PermissionOutput.render(reply.decision)
    }

    private func setActive(descriptor: Int32, id: String) {
        lock.lock()
        activeDescriptor = descriptor
        activeID = id
        lock.unlock()
    }

    private func finish(_ descriptor: Int32) {
        lock.lock()
        activeDescriptor = nil
        activeID = nil
        Darwin.close(descriptor)
        lock.unlock()
    }
}
