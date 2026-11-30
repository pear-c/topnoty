import TopNotyCore

public enum NotchTimer: Equatable, Sendable {
    case expand
    case collapse

    public var delay: Duration {
        switch self {
        case .expand: .seconds(NotchTiming.hoverExpandDelay)
        case .collapse: .seconds(NotchTiming.hoverCollapseDelay)
        }
    }
}

public enum NotchPhase: Equatable, Sendable {
    case collapsed
    case expanded(ModuleID)
}

public struct NotchState: Equatable, Sendable {
    public let phase: NotchPhase
    public let isPinned: Bool
    public let isPointerInside: Bool
    public let pendingTimer: NotchTimer?
    public let lastTab: ModuleID

    public init(
        phase: NotchPhase = .collapsed,
        isPinned: Bool = false,
        isPointerInside: Bool = false,
        pendingTimer: NotchTimer? = nil,
        lastTab: ModuleID
    ) {
        self.phase = phase
        self.isPinned = isPinned
        self.isPointerInside = isPointerInside
        self.pendingTimer = pendingTimer
        self.lastTab = lastTab
    }

    public var selectedTab: ModuleID? {
        if case .expanded(let tab) = phase { return tab }
        return nil
    }

    public var isExpanded: Bool { selectedTab != nil }

    func with(
        phase: NotchPhase? = nil,
        isPinned: Bool? = nil,
        isPointerInside: Bool? = nil,
        pendingTimer: NotchTimer?? = nil,
        lastTab: ModuleID? = nil
    ) -> NotchState {
        NotchState(
            phase: phase ?? self.phase,
            isPinned: isPinned ?? self.isPinned,
            isPointerInside: isPointerInside ?? self.isPointerInside,
            pendingTimer: pendingTimer ?? self.pendingTimer,
            lastTab: lastTab ?? self.lastTab
        )
    }
}

public enum NotchEvent: Equatable, Sendable {
    case pointerEntered
    case pointerExited
    case clicked
    case tabSelected(ModuleID)
    case pinToggled
    case timerFired(NotchTimer)
    case collapseRequested
}

/// What the reducer needs to know about the world at the moment an event arrives.
public struct NotchContext: Equatable, Sendable {
    public let trigger: ExpandTrigger
    /// Module owning the highest-priority live activity, if any.
    public let liveTab: ModuleID?
    public let isDragging: Bool

    public init(trigger: ExpandTrigger, liveTab: ModuleID? = nil, isDragging: Bool = false) {
        self.trigger = trigger
        self.liveTab = liveTab
        self.isDragging = isDragging
    }
}

public enum NotchEffect: Equatable, Sendable {
    case schedule(NotchTimer)
    case cancel(NotchTimer)
}

public enum NotchStateMachine {
    public typealias Transition = (state: NotchState, effects: [NotchEffect])

    public static func reduce(
        _ state: NotchState,
        _ event: NotchEvent,
        context: NotchContext
    ) -> Transition {
        switch event {
        case .pointerEntered: pointerEntered(state, context)
        case .pointerExited: pointerExited(state)
        case .clicked: clicked(state, context)
        case .tabSelected(let tab): tabSelected(state, tab)
        case .pinToggled: pinToggled(state)
        case .timerFired(let timer): timerFired(state, timer, context)
        case .collapseRequested: collapse(state.with(isPinned: false))
        }
    }

    static func openingTab(_ state: NotchState, _ context: NotchContext) -> ModuleID {
        context.liveTab ?? state.lastTab
    }

    private static func pointerEntered(_ state: NotchState, _ context: NotchContext) -> Transition {
        let inside = state.with(isPointerInside: true)
        if state.isExpanded {
            return cancelPending(inside, ifMatching: .collapse)
        }
        let expandsOnHover = context.trigger == .hover || context.isDragging
        guard expandsOnHover, state.pendingTimer != .expand else { return (inside, []) }
        return (inside.with(pendingTimer: .expand), [.schedule(.expand)])
    }

    private static func pointerExited(_ state: NotchState) -> Transition {
        let outside = state.with(isPointerInside: false)
        guard state.isExpanded else {
            return cancelPending(outside, ifMatching: .expand)
        }
        guard !state.isPinned, state.pendingTimer != .collapse else { return (outside, []) }
        return (outside.with(pendingTimer: .collapse), [.schedule(.collapse)])
    }

    private static func clicked(_ state: NotchState, _ context: NotchContext) -> Transition {
        guard !state.isExpanded else { return (state, []) }
        return expand(state, context)
    }

    private static func tabSelected(_ state: NotchState, _ tab: ModuleID) -> Transition {
        guard state.isExpanded else { return (state, []) }
        return (state.with(phase: .expanded(tab), lastTab: tab), [])
    }

    private static func pinToggled(_ state: NotchState) -> Transition {
        let toggled = state.with(isPinned: !state.isPinned)
        if toggled.isPinned {
            return cancelPending(toggled, ifMatching: .collapse)
        }
        guard state.isExpanded, !state.isPointerInside else { return (toggled, []) }
        return (toggled.with(pendingTimer: .collapse), [.schedule(.collapse)])
    }

    private static func timerFired(
        _ state: NotchState,
        _ timer: NotchTimer,
        _ context: NotchContext
    ) -> Transition {
        guard state.pendingTimer == timer else { return (state, []) }
        let cleared = state.with(pendingTimer: .some(nil))
        switch timer {
        case .expand:
            return state.isExpanded ? (cleared, []) : expand(cleared, context)
        case .collapse:
            return state.isPinned ? (cleared, []) : collapse(cleared)
        }
    }

    private static func expand(_ state: NotchState, _ context: NotchContext) -> Transition {
        let tab = openingTab(state, context)
        let effects: [NotchEffect] = state.pendingTimer.map { [.cancel($0)] } ?? []
        return (state.with(phase: .expanded(tab), pendingTimer: .some(nil), lastTab: tab), effects)
    }

    private static func collapse(_ state: NotchState) -> Transition {
        let effects: [NotchEffect] = state.pendingTimer.map { [.cancel($0)] } ?? []
        let lastTab = state.selectedTab ?? state.lastTab
        return (state.with(phase: .collapsed, pendingTimer: .some(nil), lastTab: lastTab), effects)
    }

    private static func cancelPending(
        _ state: NotchState,
        ifMatching timer: NotchTimer
    ) -> Transition {
        guard state.pendingTimer == timer else { return (state, []) }
        return (state.with(pendingTimer: .some(nil)), [.cancel(timer)])
    }
}
