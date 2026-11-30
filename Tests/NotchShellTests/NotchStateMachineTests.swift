import Testing
import TopNotyCore

@testable import NotchShell

/// One test group per row of the ARCHITECTURE state / event tables.
@Suite struct NotchStateMachineTests {
    private let hover = NotchContext(trigger: .hover)
    private let click = NotchContext(trigger: .click)
    private let collapsed = NotchState(lastTab: .player)

    private func expanded(
        _ tab: ModuleID = .player,
        pinned: Bool = false,
        inside: Bool = true,
        pending: NotchTimer? = nil
    ) -> NotchState {
        NotchState(
            phase: .expanded(tab),
            isPinned: pinned,
            isPointerInside: inside,
            pendingTimer: pending,
            lastTab: tab
        )
    }

    private func run(
        _ state: NotchState,
        _ events: [NotchEvent],
        _ context: NotchContext
    ) -> NotchStateMachine.Transition {
        events.reduce((state: state, effects: [NotchEffect]())) { result, event in
            let next = NotchStateMachine.reduce(result.state, event, context: context)
            return (next.state, result.effects + next.effects)
        }
    }

    // MARK: states

    @Test func initialStateIsCollapsed() {
        #expect(collapsed.phase == .collapsed)
        #expect(!collapsed.isExpanded)
        #expect(collapsed.selectedTab == nil)
    }

    @Test func expandedStateCarriesTab() {
        #expect(expanded(.tray).selectedTab == .tray)
        #expect(expanded(.tray).isExpanded)
    }

    // MARK: pointer enters (hover mode) → expanded after 80 ms

    @Test func hoverEntrySchedulesExpandTimer() {
        let result = NotchStateMachine.reduce(collapsed, .pointerEntered, context: hover)

        #expect(result.state.phase == .collapsed)
        #expect(result.state.isPointerInside)
        #expect(result.state.pendingTimer == .expand)
        #expect(result.effects == [.schedule(.expand)])
        #expect(NotchTimer.expand.delay == .milliseconds(80))
    }

    @Test func expandTimerFiringExpands() {
        let result = run(collapsed, [.pointerEntered, .timerFired(.expand)], hover)

        #expect(result.state.phase == .expanded(.player))
        #expect(result.state.pendingTimer == nil)
    }

    @Test func leavingBeforeExpandTimerCancelsIt() {
        let result = run(collapsed, [.pointerEntered, .pointerExited], hover)

        #expect(result.state.phase == .collapsed)
        #expect(result.state.pendingTimer == nil)
        #expect(result.effects == [.schedule(.expand), .cancel(.expand)])
    }

    @Test func staleExpandTimerIsIgnored() {
        let result = run(collapsed, [.pointerEntered, .pointerExited, .timerFired(.expand)], hover)

        #expect(result.state.phase == .collapsed)
    }

    @Test func clickModeEntryDoesNotExpand() {
        let result = run(collapsed, [.pointerEntered, .timerFired(.expand)], click)

        #expect(result.state.phase == .collapsed)
        #expect(result.state.isPointerInside)
        #expect(result.effects.isEmpty)
    }

    // Extension of the table: a drag cannot click, so it expands in click mode too.
    @Test func dragEntryExpandsEvenInClickMode() {
        let dragging = NotchContext(trigger: .click, isDragging: true)

        let result = run(collapsed, [.pointerEntered, .timerFired(.expand)], dragging)

        #expect(result.state.phase == .expanded(.player))
    }

    // MARK: click (click mode, collapsed) → expanded

    @Test func clickExpandsImmediatelyInClickMode() {
        let result = run(collapsed, [.pointerEntered, .clicked], click)

        #expect(result.state.phase == .expanded(.player))
        #expect(result.effects.isEmpty)
    }

    @Test func clickDuringHoverDelayExpandsAndCancelsTimer() {
        let result = run(collapsed, [.pointerEntered, .clicked], hover)

        #expect(result.state.phase == .expanded(.player))
        #expect(result.state.pendingTimer == nil)
        #expect(result.effects == [.schedule(.expand), .cancel(.expand)])
    }

    @Test func clickWhileExpandedChangesNothing() {
        let state = expanded(.claude)

        let result = NotchStateMachine.reduce(state, .clicked, context: click)

        #expect(result.state == state)
        #expect(result.effects.isEmpty)
    }

    // MARK: pointer leaves → collapsed after 260 ms unless pinned; re-entry cancels

    @Test func exitSchedulesCollapseTimer() {
        let result = NotchStateMachine.reduce(expanded(), .pointerExited, context: hover)

        #expect(result.state.isExpanded)
        #expect(!result.state.isPointerInside)
        #expect(result.state.pendingTimer == .collapse)
        #expect(result.effects == [.schedule(.collapse)])
        #expect(NotchTimer.collapse.delay == .milliseconds(260))
    }

    @Test func collapseTimerFiringCollapsesAndRemembersTab() {
        let result = run(expanded(.tray), [.pointerExited, .timerFired(.collapse)], hover)

        #expect(result.state.phase == .collapsed)
        #expect(result.state.lastTab == .tray)
    }

    @Test func exitCollapsesInClickModeToo() {
        let result = run(expanded(), [.pointerExited, .timerFired(.collapse)], click)

        #expect(result.state.phase == .collapsed)
    }

    @Test func reentryWithinDelayCancelsCollapse() {
        let result = run(
            expanded(), [.pointerExited, .pointerEntered, .timerFired(.collapse)], hover)

        #expect(result.state.phase == .expanded(.player))
        #expect(result.state.pendingTimer == nil)
        #expect(result.effects == [.schedule(.collapse), .cancel(.collapse)])
    }

    @Test func exitWhilePinnedDoesNotCollapse() {
        let result = run(expanded(pinned: true), [.pointerExited], hover)

        #expect(result.state.isExpanded)
        #expect(result.state.pendingTimer == nil)
        #expect(result.effects.isEmpty)
    }

    // MARK: tab selection → expanded(selected tab)

    @Test func selectingTabSwitchesAndRemembersIt() {
        let result = NotchStateMachine.reduce(
            expanded(.player), .tabSelected(.claude), context: hover)

        #expect(result.state.phase == .expanded(.claude))
        #expect(result.state.lastTab == .claude)
    }

    @Test func selectingTabWhileCollapsedIsIgnored() {
        let result = NotchStateMachine.reduce(collapsed, .tabSelected(.claude), context: hover)

        #expect(result.state == collapsed)
    }

    // MARK: pin on / off

    @Test func pinningCancelsPendingCollapse() {
        let state = expanded(inside: false, pending: .collapse)

        let result = NotchStateMachine.reduce(state, .pinToggled, context: hover)

        #expect(result.state.isPinned)
        #expect(result.state.pendingTimer == nil)
        #expect(result.effects == [.cancel(.collapse)])
    }

    @Test func unpinningWithPointerInsideKeepsExpanded() {
        let result = NotchStateMachine.reduce(expanded(pinned: true), .pinToggled, context: hover)

        #expect(!result.state.isPinned)
        #expect(result.state.isExpanded)
        #expect(result.effects.isEmpty)
    }

    @Test func unpinningWithPointerOutsideSchedulesCollapse() {
        let state = expanded(pinned: true, inside: false)

        let result = run(state, [.pinToggled, .timerFired(.collapse)], hover)

        #expect(result.state.phase == .collapsed)
        #expect(result.effects == [.schedule(.collapse)])
    }

    @Test func collapseTimerIgnoredOncePinned() {
        let result = run(expanded(), [.pointerExited, .pinToggled, .timerFired(.collapse)], hover)

        #expect(result.state.isExpanded)
    }

    // MARK: which tab opens

    @Test func opensOnHighestPriorityLiveActivityTab() {
        let live = NotchContext(trigger: .click, liveTab: .claude)
        let state = NotchState(lastTab: .tray)

        let result = NotchStateMachine.reduce(state, .clicked, context: live)

        #expect(result.state.phase == .expanded(.claude))
        #expect(result.state.lastTab == .claude)
    }

    @Test func opensOnLastViewedTabWithoutLiveActivity() {
        let result = run(
            collapsed,
            [.clicked, .tabSelected(.tray), .collapseRequested, .clicked],
            click
        )

        #expect(result.state.phase == .expanded(.tray))
    }

    // MARK: programmatic collapse (NotchShell.collapse)

    @Test func collapseRequestClearsPinAndTimers() {
        let state = expanded(.claude, pinned: true, inside: false)

        let result = NotchStateMachine.reduce(state, .collapseRequested, context: hover)

        #expect(result.state.phase == .collapsed)
        #expect(!result.state.isPinned)
        #expect(result.state.lastTab == .claude)
    }

    @Test func collapseRequestCancelsPendingExpand() {
        let result = run(collapsed, [.pointerEntered, .collapseRequested], hover)

        #expect(result.state.pendingTimer == nil)
        #expect(result.effects == [.schedule(.expand), .cancel(.expand)])
    }
}
