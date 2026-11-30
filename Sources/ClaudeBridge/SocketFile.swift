import ClaudeProtocol
import Darwin
import Foundation

enum SocketFile {
    static let directoryMode: mode_t = 0o700
    static let socketMode: mode_t = 0o600

    /// Creates the directory 0700 and refuses one that another user owns or that is a link.
    static func prepareDirectory(_ url: URL) throws {
        let path = url.path(percentEncoded: false)
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: Int(directoryMode)]
        )
        var info = stat()
        guard lstat(path, &info) == 0 else { throw BridgeServerError.system("lstat", errno) }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == geteuid() else {
            throw BridgeServerError.unsafeDirectory(path)
        }
        if info.st_mode & 0o777 != directoryMode, chmod(path, directoryMode) != 0 {
            throw BridgeServerError.system("chmod", errno)
        }
    }

    /// Unlinks a socket left by a crashed run. A live server or a non-socket file is an error.
    static func removeStale(at path: String) throws {
        var info = stat()
        guard lstat(path, &info) == 0 else { return }
        guard info.st_mode & S_IFMT == S_IFSOCK else { throw BridgeServerError.notASocket(path) }
        if let descriptor = UnixSocket.connect(path: path) {
            Darwin.close(descriptor)
            throw BridgeServerError.alreadyRunning
        }
        guard unlink(path) == 0 else { throw BridgeServerError.system("unlink", errno) }
    }

    static func listen(at path: String, backlog: Int32) throws -> (Int32, ino_t) {
        var address = try UnixSocket.makeAddress(path: path)
        let descriptor = try UnixSocket.makeStreamSocket()
        do {
            let bound = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            guard bound == 0 else { throw BridgeServerError.system("bind", errno) }
            guard chmod(path, socketMode) == 0 else {
                throw BridgeServerError.system("chmod", errno)
            }
            guard Darwin.listen(descriptor, backlog) == 0 else {
                throw BridgeServerError.system("listen", errno)
            }
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
            var info = stat()
            guard lstat(path, &info) == 0 else { throw BridgeServerError.system("lstat", errno) }
            return (descriptor, info.st_ino)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    /// Leaves the path alone if another process already replaced the socket.
    static func remove(at path: String, ifInode inode: ino_t) {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_ino == inode else { return }
        unlink(path)
    }
}
