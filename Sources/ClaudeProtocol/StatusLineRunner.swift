import Darwin
import Foundation

public struct StatusLineResult: Sendable, Equatable {
    public let stdout: Data
    public let exitCode: Int32

    public init(stdout: Data, exitCode: Int32) {
        self.stdout = stdout
        self.exitCode = exitCode
    }

    public static let empty = StatusLineResult(stdout: Data(), exitCode: 0)
}

/// `topnoty-hook statusline`: reports the payload to the app and runs the wrapped command with
/// the same stdin. The report runs beside the command and can neither delay nor change what
/// the command prints.
public final class StatusLineRunner: @unchecked Sendable {
    static let connectTimeout: TimeInterval = 0.2
    static let sendTimeoutSeconds = 1
    /// Upper bound on waiting for the report after the command is done.
    static let reportWaitLimit: TimeInterval = 0.5

    private let socketPath: String
    private let shellPath: String
    private let lock = NSLock()
    private var child: Process?

    public init(socketPath: String, shellPath: String = "/bin/sh") {
        self.socketPath = socketPath
        self.shellPath = shellPath
    }

    public func run(input: Data, originalCommand: String?) -> StatusLineResult {
        let reported = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async { [self] in
            report(input)
            reported.signal()
        }
        let result = originalCommand.map { runOriginal($0, input: input) } ?? .empty
        _ = reported.wait(timeout: .now() + Self.reportWaitLimit)
        return result
    }

    /// Called from the SIGTERM handler: Claude Code cancels a statusLine run it no longer needs.
    public func terminateChild() {
        lock.lock()
        defer { lock.unlock() }
        guard let child, child.isRunning else { return }
        kill(child.processIdentifier, SIGTERM)
    }

    func report(_ input: Data) {
        guard input.count <= ClaudeProtocol.maximumMessageBytes,
            let payload = try? JSONValue.parse(input),
            let trimmed = StatusLine.trimmed(payload),
            let descriptor = UnixSocket.connect(path: socketPath, timeout: Self.connectTimeout)
        else { return }
        defer { Darwin.close(descriptor) }
        guard UnixSocket.isPeerSameUser(descriptor) else { return }
        UnixSocket.setSendTimeout(descriptor, seconds: Self.sendTimeoutSeconds)
        let message = HookMessage(
            kind: .status, id: UUID().uuidString.lowercased(), payload: trimmed)
        UnixSocket.writeAll(descriptor, message.encodedLine())
    }

    private func runOriginal(_ command: String, input: Data) -> StatusLineResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shellPath)
        process.arguments = ["-c", command]
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        lock.lock()
        do {
            try process.run()
        } catch {
            lock.unlock()
            return .empty
        }
        child = process
        lock.unlock()
        DispatchQueue.global(qos: .utility).async {
            // A command that never reads stdin closes the pipe; the write then fails harmlessly.
            try? stdin.fileHandleForWriting.write(contentsOf: input)
            try? stdin.fileHandleForWriting.close()
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        exited.wait()
        let status = process.terminationStatus
        let code = process.terminationReason == .uncaughtSignal ? 128 + status : status
        return StatusLineResult(stdout: output, exitCode: code)
    }
}
