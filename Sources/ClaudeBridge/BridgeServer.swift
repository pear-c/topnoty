import ClaudeProtocol
import Darwin
import Foundation

public enum BridgeServerError: Error, Equatable {
    case unsafeDirectory(String)
    case notASocket(String)
    case alreadyRunning
    case system(String, Int32)
}

public enum BridgeIncoming: Sendable, Equatable {
    case permission(id: String, payload: JSONValue)
    case event(payload: JSONValue)
    /// A trimmed statusLine payload from `topnoty-hook statusline`.
    case status(payload: JSONValue)
    /// The hook sent `cancel`, hung up, or timed out before a reply.
    case cancelled(id: String)
}

/// Unix socket server for `topnoty-hook`. Directory 0700, socket 0600, peers must share our
/// uid. All mutable state lives on `queue`; `deliver` is called there too.
public final class BridgeServer: @unchecked Sendable {
    static let listenBacklog: Int32 = 16
    static let readChunk = 64 * 1024
    /// A peer that connects but sends no line in this time is dropped; a waiting permission
    /// request has already sent its line and is never timed out here.
    public static let defaultFirstLineTimeout: TimeInterval = 5

    public let socketURL: URL
    private let firstLineTimeout: TimeInterval
    private let deliver: @Sendable (BridgeIncoming) -> Void
    private let queue = DispatchQueue(label: "io.github.pear-c.topnoty.bridge")
    private var listenSource: DispatchSourceRead?
    private var socketInode: ino_t?
    private var connections: [Int32: BridgeConnection] = [:]
    private var pendingDescriptors: [String: Int32] = [:]

    public init(
        socketURL: URL,
        firstLineTimeout: TimeInterval = BridgeServer.defaultFirstLineTimeout,
        deliver: @escaping @Sendable (BridgeIncoming) -> Void
    ) {
        self.socketURL = socketURL
        self.firstLineTimeout = firstLineTimeout
        self.deliver = deliver
    }

    public func start() throws {
        let path = socketURL.path(percentEncoded: false)
        try SocketFile.prepareDirectory(socketURL.deletingLastPathComponent())
        try SocketFile.removeStale(at: path)
        let (descriptor, inode) = try SocketFile.listen(at: path, backlog: Self.listenBacklog)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending(on: descriptor) }
        source.setCancelHandler { Darwin.close(descriptor) }
        queue.sync {
            listenSource = source
            socketInode = inode
        }
        source.resume()
    }

    public func stop() {
        queue.sync {
            listenSource?.cancel()
            listenSource = nil
            for descriptor in Array(connections.keys) {
                closeConnection(descriptor, notify: false)
            }
            if let socketInode {
                SocketFile.remove(at: socketURL.path(percentEncoded: false), ifInode: socketInode)
            }
            socketInode = nil
        }
    }

    public func reply(id: String, decision: Decision) {
        queue.async { [self] in
            guard let descriptor = pendingDescriptors[id] else { return }
            UnixSocket.writeAll(descriptor, HookReply(id: id, decision: decision).encodedLine())
            closeConnection(descriptor, notify: false)
        }
    }

    /// Closes the hook's connection without an answer, so Claude Code keeps its own prompt.
    public func release(id: String) {
        queue.async { [self] in
            guard let descriptor = pendingDescriptors[id] else { return }
            closeConnection(descriptor, notify: false)
        }
    }

    private func acceptPending(on listenDescriptor: Int32) {
        while true {
            let descriptor = Darwin.accept(listenDescriptor, nil, nil)
            guard descriptor >= 0 else { return }
            guard UnixSocket.isPeerSameUser(descriptor) else {
                Darwin.close(descriptor)
                continue
            }
            var enabled: Int32 = 1
            setsockopt(
                descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled,
                socklen_t(MemoryLayout<Int32>.size))
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in self?.readAvailable(on: descriptor) }
            source.setCancelHandler { Darwin.close(descriptor) }
            let connection = BridgeConnection(source: source)
            connections[descriptor] = connection
            source.resume()
            dropIfSilent(connection, descriptor: descriptor)
        }
    }

    private func dropIfSilent(_ connection: BridgeConnection, descriptor: Int32) {
        queue.asyncAfter(deadline: .now() + firstLineTimeout) { [weak self, weak connection] in
            guard let self, let connection, self.connections[descriptor] === connection,
                !connection.hasReceivedLine
            else { return }
            self.closeConnection(descriptor, notify: false)
        }
    }

    private func readAvailable(on descriptor: Int32) {
        guard let connection = connections[descriptor] else { return }
        var chunk = [UInt8](repeating: 0, count: Self.readChunk)
        let count = Darwin.read(descriptor, &chunk, chunk.count)
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        guard count > 0 else {
            closeConnection(descriptor, notify: true)
            return
        }
        connection.buffer.append(contentsOf: chunk[0..<count])
        while connections[descriptor] != nil, let line = connection.takeLine() {
            guard handle(line: line, from: descriptor, connection: connection) else {
                closeConnection(descriptor, notify: true)
                return
            }
        }
        if connection.buffer.count > ClaudeProtocol.maximumMessageBytes {
            closeConnection(descriptor, notify: true)
        }
    }

    /// Returns false when the peer broke the protocol and must be dropped.
    private func handle(line: [UInt8], from descriptor: Int32, connection: BridgeConnection)
        -> Bool
    {
        guard let message = try? HookMessage.decode(line: line) else { return false }
        switch message.kind {
        case .permission:
            guard connection.requestID == nil, pendingDescriptors[message.id] == nil,
                let payload = message.payload
            else { return false }
            connection.requestID = message.id
            pendingDescriptors[message.id] = descriptor
            deliver(.permission(id: message.id, payload: payload))
        case .event:
            guard let payload = message.payload else { return false }
            deliver(.event(payload: payload))
        case .status:
            guard let payload = message.payload else { return false }
            deliver(.status(payload: payload))
        case .cancel:
            guard connection.requestID == message.id else { return false }
            closeConnection(descriptor, notify: true)
        }
        return true
    }

    private func closeConnection(_ descriptor: Int32, notify: Bool) {
        guard let connection = connections.removeValue(forKey: descriptor) else { return }
        if let id = connection.requestID, pendingDescriptors.removeValue(forKey: id) != nil,
            notify
        {
            deliver(.cancelled(id: id))
        }
        connection.source.cancel()
    }
}

/// Touched only on `BridgeServer.queue`, which is what makes the unchecked conformance safe.
final class BridgeConnection: @unchecked Sendable {
    let source: DispatchSourceRead
    var buffer: [UInt8] = []
    var requestID: String?
    var hasReceivedLine = false
    /// Bytes already searched for a newline, so large messages are scanned once.
    private var scannedCount = 0

    init(source: DispatchSourceRead) {
        self.source = source
    }

    func takeLine() -> [UInt8]? {
        guard let newline = buffer[scannedCount...].firstIndex(of: UInt8(ascii: "\n")) else {
            scannedCount = buffer.count
            return nil
        }
        let line = Array(buffer[...newline])
        buffer.removeSubrange(...newline)
        scannedCount = 0
        hasReceivedLine = true
        return line
    }
}
