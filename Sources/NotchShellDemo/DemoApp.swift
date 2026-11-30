import AppKit
import NotchShell
import TopNotyCore

enum DemoScenario: String, CaseIterable {
    case idle, playing, approval, drag
}

struct DemoOptions {
    var scenario: DemoScenario?
    var trigger: ExpandTrigger = .hover
    var scope: DisplayScope = .all
    var expandTab: ModuleID?
    var cycleSeconds: Double = 4

    static let usage = """
        usage: swift run NotchShellDemo [--scenario idle|playing|approval|drag]
                                        [--trigger hover|click] [--screens all|builtInOnly]
                                        [--expand player|tray|claude]
        Without --scenario the live activity cycles every 4 s. Quit with Ctrl-C.
        """

    static func parse(_ arguments: [String]) -> DemoOptions {
        var options = DemoOptions()
        var iterator = arguments.makeIterator()
        while let flag = iterator.next() {
            let value = iterator.next() ?? ""
            switch flag {
            case "--scenario": options.scenario = require(flag, value) as DemoScenario
            case "--trigger": options.trigger = require(flag, value)
            case "--screens": options.scope = require(flag, value)
            case "--expand": options.expandTab = require(flag, value) as ModuleID
            default: fail(flag, value)
            }
        }
        return options
    }

    private static func require<Value: RawRepresentable>(
        _ flag: String,
        _ value: String
    ) -> Value where Value.RawValue == String {
        guard let parsed = Value(rawValue: value) else { fail(flag, value) }
        return parsed
    }

    private static func fail(_ flag: String, _ value: String) -> Never {
        FileHandle.standardError.write(Data("invalid option \(flag) \(value)\n\(usage)\n".utf8))
        exit(64)
    }
}

@MainActor
final class DemoApp: NSObject, NSApplicationDelegate {
    private static let defaultsSuite = "io.github.pear-c.topnoty.notchshell-demo"

    private let options: DemoOptions
    private let settings: TopNotySettings
    private let modules: [DemoModule]
    private var shell: NotchShell?
    private var cycleTimer: Timer?
    private var cycleIndex = 0

    init(options: DemoOptions) {
        self.options = options
        let defaults = UserDefaults(suiteName: Self.defaultsSuite) ?? .standard
        settings = TopNotySettings(defaults: defaults)
        settings.expandTrigger = options.trigger
        settings.displayScope = options.scope
        let accent = settings.accent.color
        modules = [
            DemoModule(.player, title: "재생", accent: accent),
            DemoModule(.tray, title: "트레이", accent: accent),
            DemoModule(.claude, title: "Claude", accent: accent),
        ]
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shell = NotchShell(modules: modules, settings: settings) {
            print("settings button pressed")
        }
        self.shell = shell
        shell.start()
        apply(options.scenario ?? .playing)
        if options.scenario == nil { startCycling() }
        if let tab = options.expandTab { shell.expand(tab: tab) }
        logFrames(reason: "start")
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.logFrames(reason: "screen change") }
        }
    }

    private func startCycling() {
        cycleTimer = Timer.scheduledTimer(withTimeInterval: options.cycleSeconds, repeats: true) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
    }

    private func advance() {
        cycleIndex = (cycleIndex + 1) % DemoScenario.allCases.count
        apply(DemoScenario.allCases[cycleIndex])
    }

    private func apply(_ scenario: DemoScenario) {
        let live: Set<ModuleID> =
            switch scenario {
            case .idle: []
            case .playing: [.player]
            case .approval: [.player, .claude]
            case .drag: [.player, .tray]
            }
        for module in modules { module.setLive(live.contains(module.id)) }
        print("scenario: \(scenario.rawValue)")
    }

    private func logFrames(reason: String) {
        let frames = shell?.panelFrames.map { NSStringFromRect($0) } ?? []
        print("panels (\(reason)): \(frames.joined(separator: " | "))")
    }
}
