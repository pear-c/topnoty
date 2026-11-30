import Foundation
import os

public struct AdapterPaths: Sendable, Equatable {
    public let script: URL
    public let framework: URL

    public init(script: URL, framework: URL) {
        self.script = script
        self.framework = framework
    }

    func arguments(for command: [String]) -> [String] {
        [script.path, framework.path] + command
    }
}

public struct RetryPolicy: Sendable, Equatable {
    public let delays: [Duration]

    public static let standard = RetryPolicy(delays: [.seconds(2), .seconds(8), .seconds(30)])

    public init(delays: [Duration]) {
        self.delays = delays
    }

    /// 연속 실패 횟수(1부터)에 대한 재시도 대기. nil 이면 포기한다.
    public func delay(afterFailures failures: Int) -> Duration? {
        guard failures >= 1, failures <= delays.count else { return nil }
        return delays[failures - 1]
    }
}

public enum AdapterExit: Sendable, Equatable {
    case exited(Int32)
    case signaled(Int32)
}

public enum AdapterEvent: Sendable, Equatable {
    case output(AdapterOutput)
    case restarting(attempt: Int, delay: Duration)
    case gaveUp
}

public struct AdapterSupervisor: Sendable {
    public typealias Launch = @Sendable (_ onLine: @Sendable (String) -> Void) async -> AdapterExit
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    private static let logger = Logger(subsystem: "TopNoty", category: "NowPlaying")

    let launch: Launch
    let policy: RetryPolicy
    let sleep: Sleep

    public init(
        policy: RetryPolicy = .standard,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) },
        launch: @escaping Launch
    ) {
        self.policy = policy
        self.sleep = sleep
        self.launch = launch
    }

    public func events() -> AsyncStream<AdapterEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: AdapterEvent.self)
        let task = Task { await run(into: continuation) }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func run(into continuation: AsyncStream<AdapterEvent>.Continuation) async {
        var failures = 0
        while !Task.isCancelled {
            let receivedData = OSAllocatedUnfairLock(initialState: false)
            let status = await launch { line in
                // 줄 하나가 깨져도 스트림 전체를 버리지 않으려고 그 줄만 건너뛴다
                do {
                    guard let output = try AdapterLine.parse(line) else { return }
                    receivedData.withLock { $0 = true }
                    continuation.yield(.output(output))
                } catch {
                    Self.logger.debug("파싱 불가 줄 무시")
                }
            }
            if Task.isCancelled { break }
            // adapter 규칙: fatal 뒤 재호출 금지. 시그널 종료만 일시적 장애로 보고 다시 띄운다
            guard case .signaled = status else {
                continuation.yield(.gaveUp)
                break
            }
            failures = receivedData.withLock { $0 } ? 1 : failures + 1
            guard let delay = policy.delay(afterFailures: failures) else {
                continuation.yield(.gaveUp)
                break
            }
            continuation.yield(.restarting(attempt: failures, delay: delay))
            do { try await sleep(delay) } catch { break }
        }
        continuation.finish()
    }
}

public enum AdapterProcess {
    static let perlPath = "/usr/bin/perl"

    public static func supervisor(paths: AdapterPaths) -> AdapterSupervisor {
        AdapterSupervisor { onLine in
            await run(paths: paths, command: ["stream", "--no-diff", "--micros"], onLine: onLine)
        }
    }

    /// `send` · `seek` 같은 일회성 명령. 성공하면 true.
    public static func execute(paths: AdapterPaths, command: [String]) async -> Bool {
        await run(paths: paths, command: command, onLine: { _ in }) == .exited(0)
    }

    static func run(
        paths: AdapterPaths,
        command: [String],
        onLine: @Sendable (String) -> Void
    ) async -> AdapterExit {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: perlPath)
        process.arguments = paths.arguments(for: command)
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let (statuses, statusContinuation) = AsyncStream.makeStream(of: AdapterExit.self)
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            statusContinuation.yield(
                finished.terminationReason == .uncaughtSignal ? .signaled(status) : .exited(status)
            )
            statusContinuation.finish()
        }
        let handle = ProcessHandle(process)
        return await withTaskCancellationHandler {
            do { try process.run() } catch { return .exited(-1) }
            do {
                for try await line in stdout.fileHandleForReading.bytes.lines { onLine(line) }
            } catch {
                handle.terminate()
            }
            for await status in statuses { return status }
            return .exited(-1)
        } onCancel: {
            handle.terminate()
        }
    }
}

private final class ProcessHandle: @unchecked Sendable {
    private let process: Process

    init(_ process: Process) { self.process = process }

    func terminate() {
        if process.isRunning { process.terminate() }
    }
}
