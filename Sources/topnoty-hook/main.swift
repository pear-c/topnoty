import ClaudeProtocol
import Darwin
import Foundation

// Usage: topnoty-hook [--socket <path>] [--wait <seconds>]
// Always exits 0 and prints nothing unless the app answered allow or deny.
//
// Usage: topnoty-hook statusline [<command, base64url>] [--socket <path>]
// Prints what the wrapped command prints and exits with its code; no command, no output.

struct Options {
    var socketPath = BridgePaths.defaultSocketURL.path(percentEncoded: false)
    var wait = ClaudeProtocol.permissionWaitSeconds
    var isStatusLine = false
    var wrappedArgument: String?

    init(arguments: [String]) {
        isStatusLine = arguments.first == StatusLine.subcommand
        var iterator = arguments.dropFirst(isStatusLine ? 1 : 0).makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--socket": iterator.next().map { socketPath = $0 }
            case "--wait": iterator.next().flatMap(TimeInterval.init).map { wait = $0 }
            default: if isStatusLine, wrappedArgument == nil { wrappedArgument = argument }
            }
        }
    }
}

func readStandardInput(limit: Int) -> Data? {
    var data = Data()
    while let chunk = try? FileHandle.standardInput.read(upToCount: 64 * 1024), !chunk.isEmpty {
        data.append(chunk)
        if data.count > limit { return nil }
    }
    return data
}

func installCancelOnTermination(_ client: HookClient) -> [DispatchSourceSignal] {
    [SIGTERM, SIGINT, SIGHUP].map { signalNumber in
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
        source.setEventHandler {
            client.cancelPending()
            exit(0)
        }
        source.resume()
        return source
    }
}

func readAllStandardInput() -> Data {
    var data = Data()
    while let chunk = try? FileHandle.standardInput.read(upToCount: 64 * 1024), !chunk.isEmpty {
        data.append(chunk)
    }
    return data
}

/// The wrapped command must see the same stdin and its stdout and exit code must come back
/// untouched, so nothing here can skip running it.
func runStatusLine(_ options: Options) -> Never {
    let runner = StatusLineRunner(socketPath: options.socketPath)
    let sources = [SIGTERM, SIGINT, SIGHUP].map { signalNumber in
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
        source.setEventHandler {
            runner.terminateChild()
            exit(128 + signalNumber)
        }
        source.resume()
        return source
    }
    let original = options.wrappedArgument.flatMap(StatusLine.decode(argument:))
    let result = runner.run(input: readAllStandardInput(), originalCommand: original)
    if !result.stdout.isEmpty {
        try? FileHandle.standardOutput.write(contentsOf: result.stdout)
    }
    withExtendedLifetime(sources) {}
    exit(result.exitCode)
}

signal(SIGPIPE, SIG_IGN)
let options = Options(arguments: Array(CommandLine.arguments.dropFirst()))
if options.isStatusLine { runStatusLine(options) }
let client = HookClient(socketPath: options.socketPath, permissionWait: options.wait)
let signalSources = installCancelOnTermination(client)
if let input = readStandardInput(limit: ClaudeProtocol.maximumMessageBytes) {
    let output = client.run(input: input)
    if !output.isEmpty {
        try? FileHandle.standardOutput.write(contentsOf: output)
    }
}
withExtendedLifetime(signalSources) {}
exit(0)
