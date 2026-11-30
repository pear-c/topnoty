import ClaudeBridge
import NotchShell
import NowPlaying
import Observation
import SystemStats
import TopNotyCore
import Tray

/// Builds the enabled modules, hands them to a fresh `NotchShell`, and rebuilds both when
/// `TopNotySettings.enabledModules` changes. `NotchShell.stop()` stops every module it owns.
@MainActor
@Observable
final class ModuleAssembly {
    @ObservationIgnored private let settings: TopNotySettings
    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private let openSettings: @MainActor () -> Void
    @ObservationIgnored private let trayStore = TrayStore()
    @ObservationIgnored private var shell: NotchShell?
    @ObservationIgnored private var isRunning = false

    private(set) var claudeModule: ClaudeModule?

    init(
        settings: TopNotySettings,
        environment: AppEnvironment,
        openSettings: @escaping @MainActor () -> Void
    ) {
        self.settings = settings
        self.environment = environment
        self.openSettings = openSettings
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        rebuild()
        observeEnabledModules()
    }

    func stop() {
        isRunning = false
        tearDown()
    }

    private func rebuild() {
        tearDown()
        let modules = makeModules(settings.enabledModules)
        guard !modules.isEmpty else { return }
        let shell = NotchShell(modules: modules, settings: settings, onOpenSettings: openSettings)
        shell.start()
        self.shell = shell
    }

    private func tearDown() {
        shell?.stop()
        shell = nil
        claudeModule = nil
    }

    private func makeModules(_ enabled: Set<ModuleID>) -> [any NotchModule] {
        ModuleID.allCases.filter(enabled.contains).map(makeModule)
    }

    private func makeModule(_ id: ModuleID) -> any NotchModule {
        switch id {
        case .player:
            return NowPlayingModule(paths: environment.adapterPaths, settings: settings)
        case .tray:
            let settings = settings
            return TrayModule(store: trayStore, accent: { settings.accent.color })
        case .claude:
            let module = ClaudeModule(settings: settings)
            claudeModule = module
            return module
        case .system:
            return SystemModule(settings: settings)
        }
    }

    private func observeEnabledModules() {
        withObservationTracking {
            _ = settings.enabledModules
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.rebuild()
                self.observeEnabledModules()
            }
        }
    }
}
