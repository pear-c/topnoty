import Foundation
import Testing
import TopNotyCore

@testable import NowPlaying

private actor Gate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}

@MainActor @Suite struct ModuleTests {
    private func makeModule(gate: Gate) -> NowPlayingModule {
        let defaults = UserDefaults(suiteName: "NowPlayingTests.\(UUID().uuidString)")!
        return NowPlayingModule(
            settings: TopNotySettings(defaults: defaults),
            events: { AsyncStream { _ in } },
            sendCommand: { _ in },
            sleep: { _ in await gate.wait() }
        )
    }

    private func info(playing: Bool) -> AdapterEvent {
        .output(.info(NowPlayingInfo(title: "t", isPlaying: playing, bundleIdentifier: "x")))
    }

    @Test func liveActivityAppearsWhilePlayingWithPriority100() {
        let module = makeModule(gate: Gate())
        #expect(module.liveActivity == nil)
        module.handle(info(playing: true))
        #expect(module.liveActivity?.priority == 100)
        #expect(module.liveActivity?.id == .player)
    }

    @Test func pausedMediaKeepsActivityUntilHoldEnds() async {
        let gate = Gate()
        let module = makeModule(gate: gate)
        module.handle(info(playing: true))
        module.handle(info(playing: false))
        #expect(module.liveActivity != nil)
        await gate.open()
        for _ in 0..<100 where module.liveActivity != nil { await Task.yield() }
        #expect(module.liveActivity == nil)
    }

    @Test func resumingCancelsHold() async {
        let gate = Gate()
        let module = makeModule(gate: gate)
        module.handle(info(playing: true))
        module.handle(info(playing: false))
        module.handle(info(playing: true))
        await gate.open()
        for _ in 0..<20 { await Task.yield() }
        #expect(module.liveActivity != nil)
    }

    @Test func mediaStartedPausedShowsNoActivity() {
        let module = makeModule(gate: Gate())
        module.handle(info(playing: false))
        #expect(module.liveActivity == nil)
    }

    @Test func clearedAndGaveUpDropActivityAndFlagUnavailable() {
        let module = makeModule(gate: Gate())
        module.handle(info(playing: true))
        module.handle(.output(.cleared))
        #expect(module.liveActivity == nil)
        #expect(module.state.availability == .ready)
        module.handle(.gaveUp)
        #expect(module.state.availability == .unavailable)
        #expect(module.state.info == nil)
    }

    @Test func performSkipsWhenCommandUnavailable() {
        let module = makeModule(gate: Gate())
        #expect(!module.canPerform(.next))
        module.handle(
            .output(
                .info(
                    NowPlayingInfo(
                        title: "t",
                        supportedCommands: [MediaCommand(id: 4, isEnabled: false)]
                    ))))
        #expect(!module.canPerform(.next))
    }
}
