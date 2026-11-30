import Observation
import SwiftUI
import Testing
import TopNotyCore

@testable import NotchShell

@MainActor
@Observable
final class StubModule: NotchModule {
    let id: ModuleID
    let title: String
    var hasBadge = false
    var liveActivity: LiveActivity?
    @ObservationIgnored var panel: AnyView = AnyView(Color.clear)
    @ObservationIgnored private(set) var startCount = 0
    @ObservationIgnored private(set) var stopCount = 0

    init(_ id: ModuleID, title: String) {
        self.id = id
        self.title = title
    }

    func makePanel() -> AnyView { panel }
    func start() async { startCount += 1 }
    func stop() { stopCount += 1 }

    func goLive(priority: Int, leading: AnyView, trailing: AnyView, ring: Bool = false) {
        liveActivity = LiveActivity(
            id: id,
            priority: priority,
            leading: leading,
            trailing: trailing,
            showsRing: ring
        )
    }

    func goLive(priority: Int) {
        goLive(priority: priority, leading: AnyView(EmptyView()), trailing: AnyView(EmptyView()))
    }

    static func trio() -> [StubModule] {
        [
            StubModule(.player, title: "재생"), StubModule(.tray, title: "트레이"),
            StubModule(.claude, title: "Claude"),
        ]
    }
}

@MainActor
func makeTestSettings(trigger: ExpandTrigger = .hover) throws -> TopNotySettings {
    let defaults = try #require(
        UserDefaults(suiteName: "topnoty.notchshell.tests.\(UUID().uuidString)"))
    let settings = TopNotySettings(defaults: defaults)
    settings.expandTrigger = trigger
    return settings
}

/// Virtual time for `NotchScheduler`: nothing runs until the test advances the clock.
@MainActor
final class ManualClock {
    private struct Job {
        let id: Int
        let due: Duration
        let action: @MainActor () -> Void
    }

    private(set) var now: Duration = .zero
    private var jobs: [Job] = []
    private var nextID = 0

    var scheduler: NotchScheduler {
        NotchScheduler { [weak self] delay, action in
            guard let self else { return {} }
            let id = nextID
            nextID += 1
            jobs.append(Job(id: id, due: now + delay, action: action))
            return { [weak self] in self?.jobs.removeAll { $0.id == id } }
        }
    }

    var pendingDelays: [Duration] { jobs.map { $0.due - now } }

    func advance(by duration: Duration) {
        now += duration
        while let next = jobs.filter({ $0.due <= now }).min(by: { $0.due < $1.due }) {
            jobs.removeAll { $0.id == next.id }
            next.action()
        }
    }
}

/// A module whose `start()` suspends until cancelled, then reports whether it was.
@MainActor
@Observable
final class SuspendingModule: NotchModule {
    let id: ModuleID = .player
    let title = "재생"
    let hasBadge = false
    let liveActivity: LiveActivity? = nil
    @ObservationIgnored let finished: AsyncStream<Bool>
    @ObservationIgnored private let continuation: AsyncStream<Bool>.Continuation

    init() {
        (finished, continuation) = AsyncStream.makeStream(of: Bool.self)
    }

    func makePanel() -> AnyView { AnyView(EmptyView()) }

    func start() async {
        let stream = AsyncStream<Never> { _ in }
        for await _ in stream {}
        continuation.yield(Task.isCancelled)
        continuation.finish()
    }

    func stop() {}
}
