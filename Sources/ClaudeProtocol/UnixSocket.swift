import Darwin
import Foundation

public enum UnixSocketError: Error, Equatable {
    case pathTooLong
    case system(String, Int32)
}

/// Thin wrappers over BSD sockets shared by `topnoty-hook` and the app's server.
public enum UnixSocket {
    public static func makeAddress(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard pathBytes.count < capacity else { throw UnixSocketError.pathTooLong }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: pathBytes)
            buffer[pathBytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    public static func makeStreamSocket() throws -> Int32 {
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw UnixSocketError.system("socket", errno) }
        var enabled: Int32 = 1
        setsockopt(
            descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        return descriptor
    }

    public static let defaultConnectTimeout: TimeInterval = 1

    /// Returns nil when nothing listens there, the backlog is full or the timeout passes; never
    /// retries. Non-blocking because a blocking connect to a stalled app can wait indefinitely.
    public static func connect(path: String, timeout: TimeInterval = defaultConnectTimeout)
        -> Int32?
    {
        guard var address = try? makeAddress(path: path),
            let descriptor = try? makeStreamSocket()
        else { return nil }
        let flags = fcntl(descriptor, F_GETFL)
        _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        let connected =
            result == 0 || (errno == EINPROGRESS && finishConnect(descriptor, timeout: timeout))
        guard connected else {
            Darwin.close(descriptor)
            return nil
        }
        _ = fcntl(descriptor, F_SETFL, flags)
        return descriptor
    }

    private static func finishConnect(_ descriptor: Int32, timeout: TimeInterval) -> Bool {
        var poller = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard poll(&poller, 1, Int32(timeout * 1000)) == 1 else { return false }
        var error: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else {
            return false
        }
        return error == 0
    }

    /// Effective uid of the process on the other end, via `LOCAL_PEERCRED`.
    public static func peerUID(_ descriptor: Int32) -> uid_t? {
        var credentials = xucred()
        var length = socklen_t(MemoryLayout<xucred>.size)
        let result = getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERCRED, &credentials, &length)
        guard result == 0, credentials.cr_version == XUCRED_VERSION else { return nil }
        return credentials.cr_uid
    }

    public static func isPeerSameUser(_ descriptor: Int32) -> Bool {
        peerUID(descriptor) == geteuid()
    }

    public static func setSendTimeout(_ descriptor: Int32, seconds: Int) {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(
            descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    /// Writes everything or reports failure. Works for blocking sockets only.
    @discardableResult
    public static func writeAll(_ descriptor: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { buffer in
            var written = 0
            while written < buffer.count {
                let result = Darwin.write(
                    descriptor, buffer.baseAddress! + written, buffer.count - written)
                if result < 0, errno == EINTR { continue }
                guard result > 0 else { return false }
                written += result
            }
            return true
        }
    }

    /// Reads one `\n`-terminated line, or nil on EOF, error, overflow or deadline.
    public static func readLine(_ descriptor: Int32, limit: Int, deadline: Date) -> [UInt8]? {
        var line: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 1024)
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return nil }
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&poller, 1, Int32(min(remaining * 1000, Double(Int32.max))))
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { return nil }
            let count = Darwin.read(descriptor, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            line.append(contentsOf: chunk[0..<count])
            if let newline = line.firstIndex(of: UInt8(ascii: "\n")) {
                return Array(line[...newline])
            }
            guard line.count <= limit else { return nil }
        }
    }
}
