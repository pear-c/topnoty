import CoreGraphics
import Testing
import TopNotyCore

@testable import NotchShell

@Suite struct ScreenSelectionTests {
    private func screen(_ id: CGDirectDisplayID, builtIn: Bool, x: CGFloat = 0) -> ScreenDescriptor
    {
        ScreenDescriptor(
            displayID: id,
            isBuiltIn: builtIn,
            metrics: ScreenMetrics(
                frame: CGRect(x: x, y: 0, width: 1920, height: 1080),
                safeAreaTop: builtIn ? 32 : 0,
                auxiliaryLeftWidth: builtIn ? 800 : nil,
                auxiliaryRightWidth: builtIn ? 800 : nil
            )
        )
    }

    @Test func allScopeKeepsEveryScreen() {
        let screens = [
            screen(1, builtIn: false), screen(2, builtIn: true), screen(3, builtIn: false),
        ]

        #expect(ScreenSelection.select(screens, scope: .all) == screens)
    }

    @Test func builtInOnlyKeepsBuiltInScreen() {
        let screens = [screen(1, builtIn: false), screen(2, builtIn: true)]

        #expect(ScreenSelection.select(screens, scope: .builtInOnly).map(\.displayID) == [2])
    }

    @Test func builtInOnlyWithLidClosedSelectsNothing() {
        #expect(ScreenSelection.select([screen(1, builtIn: false)], scope: .builtInOnly).isEmpty)
    }

    @Test func planKeepsUnchangedScreensAndRebuildsMovedOnes() {
        let a = screen(1, builtIn: true)
        let b = screen(2, builtIn: false, x: 1920)
        let bMoved = screen(2, builtIn: false, x: -1920)
        let c = screen(3, builtIn: false)

        let plan = ScreenSelection.plan(current: [a, b], wanted: [a, bMoved, c])

        #expect(plan.keep == [a])
        #expect(plan.remove == [b])
        #expect(plan.add == [bMoved, c])
    }

    @Test func planRemovesUnpluggedScreen() {
        let a = screen(1, builtIn: true)
        let b = screen(2, builtIn: false)

        let plan = ScreenSelection.plan(current: [a, b], wanted: [a])

        #expect(plan.keep == [a])
        #expect(plan.remove == [b])
        #expect(plan.add.isEmpty)
    }
}
