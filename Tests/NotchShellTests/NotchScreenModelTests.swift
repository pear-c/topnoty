import CoreGraphics
import Testing
import TopNotyCore

@testable import NotchShell

@MainActor
@Suite struct NotchScreenModelTests {
    private let geometry = ScreenGeometry.notchGeometry(
        for: ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            auxiliaryLeftWidth: 663,
            auxiliaryRightWidth: 664
        )
    )

    private func makeModel(
        _ modules: [StubModule],
        trigger: ExpandTrigger = .hover,
        scheduler: NotchScheduler = ManualClock().scheduler,
        openSettings: @escaping @MainActor () -> Void = {}
    ) throws -> NotchScreenModel {
        NotchScreenModel(
            geometry: geometry,
            modules: modules,
            settings: try makeTestSettings(trigger: trigger),
            openSettings: openSettings,
            scheduler: scheduler
        )
    }

    @Test func idleWithoutLiveActivity() throws {
        let model = try makeModel(StubModule.trio())

        #expect(model.liveActivity == nil)
        #expect(model.shapeKind == .idle)
    }

    @Test func highestPriorityLiveActivityWins() throws {
        let modules = StubModule.trio()
        modules[0].goLive(priority: LiveActivityPriority.nowPlaying)
        modules[2].goLive(priority: LiveActivityPriority.claudeApproval)
        let model = try makeModel(modules)

        #expect(model.liveActivity?.id == .claude)
        #expect(model.shapeKind == .live)

        modules[1].goLive(priority: LiveActivityPriority.trayDrag)
        #expect(model.liveActivity?.id == .tray)
    }

    @Test func clickOpensLiveActivityTabAndReportsExpanded() throws {
        let modules = StubModule.trio()
        modules[2].goLive(priority: LiveActivityPriority.claudeApproval)
        let model = try makeModel(modules, trigger: .click)

        model.send(.clicked)

        #expect(model.state.phase == .expanded(.claude))
        #expect(model.shapeKind == .expanded)
    }

    @Test func firstModuleIsInitialTab() throws {
        let model = try makeModel(Array(StubModule.trio().dropFirst()), trigger: .click)

        model.send(.clicked)

        #expect(model.state.phase == .expanded(.tray))
    }

    @Test func hoverTimerExpandsOnlyAfterEightyMilliseconds() throws {
        let clock = ManualClock()
        let model = try makeModel(StubModule.trio(), scheduler: clock.scheduler)

        model.send(.pointerEntered)
        #expect(clock.pendingDelays == [.milliseconds(80)])

        clock.advance(by: .milliseconds(79))
        #expect(model.state.phase == .collapsed)

        clock.advance(by: .milliseconds(1))
        #expect(model.state.phase == .expanded(.player))
        #expect(clock.pendingDelays.isEmpty)
    }

    @Test func collapseTimerRunsAfterTwoHundredSixtyMilliseconds() throws {
        let clock = ManualClock()
        let model = try makeModel(StubModule.trio(), trigger: .click, scheduler: clock.scheduler)
        model.send(.clicked)

        model.send(.pointerExited)
        clock.advance(by: .milliseconds(259))
        #expect(model.state.isExpanded)

        clock.advance(by: .milliseconds(1))
        #expect(model.state.phase == .collapsed)
    }

    @Test func cancelledTimerNeverFires() throws {
        let clock = ManualClock()
        let model = try makeModel(StubModule.trio(), scheduler: clock.scheduler)

        model.send(.pointerEntered)
        model.send(.pointerExited)
        #expect(clock.pendingDelays.isEmpty)
        clock.advance(by: .seconds(1))

        #expect(model.state.phase == .collapsed)
    }

    @Test func cancelTimersDropsPendingWork() throws {
        let clock = ManualClock()
        let model = try makeModel(StubModule.trio(), scheduler: clock.scheduler)

        model.send(.pointerEntered)
        model.cancelTimers()
        clock.advance(by: .seconds(1))

        #expect(model.state.phase == .collapsed)
    }

    @Test func settingsClosureIsInjected() throws {
        var opened = 0
        let model = try makeModel(StubModule.trio()) { opened += 1 }

        model.openSettings()

        #expect(opened == 1)
    }
}
