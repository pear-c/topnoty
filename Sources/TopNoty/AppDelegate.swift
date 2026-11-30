import AppKit
import TopNotyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options: LaunchOptions
    private let settings = TopNotySettings()
    private var environment: AppEnvironment?
    private var assembly: ModuleAssembly?
    private var statusMenu: StatusMenu?
    private var settingsWindow: SettingsWindowController?
    private var signalSources: [DispatchSourceSignal] = []

    init(options: LaunchOptions) {
        self.options = options
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        terminateOnSignals()
        let environment = AppEnvironment.resolve(bundle: .main, options: options)
        self.environment = environment
        let openSettings: @MainActor () -> Void = { [weak self] in self?.showSettings() }
        statusMenu = StatusMenu(openSettings: openSettings)
        let assembly = ModuleAssembly(
            settings: settings, environment: environment, openSettings: openSettings)
        assembly.start()
        self.assembly = assembly
        if options.opensSettingsAtLaunch { showSettings() }
        #if DEBUG
            if let url = options.settingsSnapshotURL { settingsWindow?.snapshot(to: url) }
            if let modules = options.enabledModulesOverride { applyAfterLaunch(modules) }
        #endif
    }

    // NowPlaying leaves an orphaned perl child unless stop() runs before exit.
    func applicationWillTerminate(_ notification: Notification) {
        assembly?.stop()
    }

    #if DEBUG
        /// Changes the module set after launch, the same path a settings toggle takes.
        private func applyAfterLaunch(_ modules: Set<ModuleID>) {
            Task { @MainActor [settings] in
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    return
                }
                settings.enabledModules = modules
                print("enabledModules -> \(modules.map(\.rawValue).sorted())")
            }
        }
    #endif

    /// SIGTERM and SIGINT skip `applicationWillTerminate`; route them through it so modules stop.
    private func terminateOnSignals() {
        signalSources = [SIGTERM, SIGINT].map { signalNumber in
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            return source
        }
    }

    private func showSettings() {
        guard let environment else { return }
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                settings: settings,
                environment: environment,
                claudeModule: { [weak self] in self?.assembly?.claudeModule }
            )
        }
        settingsWindow?.show()
    }
}
