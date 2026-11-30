import AppKit
import Observation
import TopNotyCore

/// Puts one notch panel on every selected screen and keeps the set in sync with
/// screen configuration, Space changes and `TopNotySettings.displayScope`.
@MainActor
public final class NotchShell {
    private let modules: [any NotchModule]
    private let settings: TopNotySettings
    private let openSettings: @MainActor () -> Void
    private var controllers: [NotchScreenController] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var moduleTasks: [Task<Void, Never>] = []
    private var isRunning = false
    private lazy var pointerTracker = PointerTracker { [weak self] sample in
        self?.dispatch(sample)
    }

    public init(
        modules: [any NotchModule],
        settings: TopNotySettings,
        onOpenSettings: @escaping @MainActor () -> Void
    ) {
        self.modules = modules.sorted { Self.order($0.id) < Self.order($1.id) }
        self.settings = settings
        self.openSettings = onOpenSettings
    }

    /// Shows the panels, starts pointer tracking and calls `start()` on every module.
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        syncScreens()
        pointerTracker.start()
        observeSystem()
        observeDisplayScope()
        moduleTasks = modules.map { module in Task { await module.start() } }
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        pointerTracker.stop()
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
        for controller in controllers { controller.close() }
        controllers = []
        for task in moduleTasks { task.cancel() }
        moduleTasks = []
        for module in modules { module.stop() }
    }

    /// Expands every panel, optionally on a given tab, as if the notch had been clicked.
    public func expand(tab: ModuleID? = nil) {
        for controller in controllers {
            controller.send(.clicked)
            if let tab { controller.send(.tabSelected(tab)) }
        }
    }

    public func collapse() {
        for controller in controllers { controller.send(.collapseRequested) }
    }

    /// Panel frames in screen coordinates, for diagnostics.
    public var panelFrames: [CGRect] { controllers.map(\.panelFrame) }

    private func dispatch(_ sample: PointerSample) {
        for controller in controllers { controller.handle(sample) }
    }

    private func syncScreens() {
        let wanted = ScreenSelection.select(
            ScreenDescriptor.current(), scope: settings.displayScope)
        let plan = ScreenSelection.plan(current: controllers.map(\.descriptor), wanted: wanted)
        let removed = controllers.filter { plan.remove.contains($0.descriptor) }
        for controller in removed { controller.close() }
        let kept = controllers.filter { plan.keep.contains($0.descriptor) }
        let added = plan.add.map(makeController)
        controllers = kept + added
        bringAllToFront()
    }

    private func bringAllToFront() {
        for controller in controllers { controller.bringToFront() }
    }

    private func makeController(_ descriptor: ScreenDescriptor) -> NotchScreenController {
        NotchScreenController(
            descriptor: descriptor,
            modules: modules,
            settings: settings,
            openSettings: openSettings,
            onPointerActivity: { [weak self] isDragging in
                self?.pointerTracker.report(isDragging: isDragging)
            }
        )
    }

    private func observeSystem() {
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) {
            $0.syncScreens()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) {
            $0.bringAllToFront()
        }
        observe(workspace, NSWorkspace.didWakeNotification) { $0.syncScreens() }
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        perform: @escaping @MainActor (NotchShell) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isRunning else { return }
                perform(self)
            }
        }
        observers.append((center, token))
    }

    private func observeDisplayScope() {
        withObservationTracking {
            _ = settings.displayScope
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.syncScreens()
                self.observeDisplayScope()
            }
        }
    }

    private static func order(_ id: ModuleID) -> Int {
        ModuleID.allCases.firstIndex(of: id) ?? Int.max
    }
}
