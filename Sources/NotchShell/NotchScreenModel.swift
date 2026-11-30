import Observation
import SwiftUI
import TopNotyCore

/// State of one screen's notch: runs the reducer and executes its timer effects.
@MainActor
@Observable
final class NotchScreenModel {
    let geometry: NotchGeometry
    let modules: [any NotchModule]
    @ObservationIgnored let settings: TopNotySettings
    @ObservationIgnored let openSettings: @MainActor () -> Void
    @ObservationIgnored private let panels: [ModuleID: AnyView]
    @ObservationIgnored private var timers: [NotchTimer: Task<Void, Never>] = [:]
    @ObservationIgnored var isDragging = false

    private(set) var state: NotchState

    init(
        geometry: NotchGeometry,
        modules: [any NotchModule],
        settings: TopNotySettings,
        openSettings: @escaping @MainActor () -> Void
    ) {
        self.geometry = geometry
        self.modules = modules
        self.settings = settings
        self.openSettings = openSettings
        self.panels = Dictionary(
            modules.map { ($0.id, $0.makePanel()) },
            uniquingKeysWith: { first, _ in first }
        )
        self.state = NotchState(lastTab: modules.first?.id ?? .player)
    }

    var liveActivity: LiveActivity? {
        LiveActivity.highestPriority(in: modules.compactMap(\.liveActivity))
    }

    var shapeKind: NotchShapeKind {
        if state.isExpanded { return .expanded }
        return liveActivity == nil ? .idle : .live
    }

    var accent: Color { settings.accent.color }

    func panel(for tab: ModuleID) -> AnyView {
        panels[tab] ?? AnyView(EmptyView())
    }

    func module(_ id: ModuleID) -> (any NotchModule)? {
        modules.first { $0.id == id }
    }

    func send(_ event: NotchEvent) {
        let context = NotchContext(
            trigger: settings.expandTrigger,
            liveTab: liveActivity?.id,
            isDragging: isDragging
        )
        let transition = NotchStateMachine.reduce(state, event, context: context)
        if transition.state != state {
            state = transition.state
        }
        for effect in transition.effects { run(effect) }
    }

    func cancelTimers() {
        for timer in timers.values { timer.cancel() }
        timers = [:]
    }

    private func run(_ effect: NotchEffect) {
        switch effect {
        case .schedule(let timer):
            timers[timer]?.cancel()
            timers[timer] = Task { [weak self] in
                try? await Task.sleep(for: timer.delay)
                guard !Task.isCancelled else { return }
                self?.timers[timer] = nil
                self?.send(.timerFired(timer))
            }
        case .cancel(let timer):
            timers[timer]?.cancel()
            timers[timer] = nil
        }
    }
}
