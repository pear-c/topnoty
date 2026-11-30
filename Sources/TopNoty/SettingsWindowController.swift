import AppKit
import ClaudeBridge
import SwiftUI
import TopNotyCore

@MainActor
final class SettingsWindowController {
    private let window: NSWindow
    private let hook: HookController
    private let loginItem: LoginItemController
    private let usageLink: UsageLinkController

    init(
        settings: TopNotySettings,
        environment: AppEnvironment,
        claudeModule: @escaping () -> ClaudeModule?
    ) {
        hook = HookController(
            settingsURL: environment.claudeSettingsURL,
            executableURL: environment.hookExecutableURL,
            appURL: environment.appURL
        )
        loginItem = LoginItemController(isBundled: environment.isBundled, settings: settings)
        usageLink = UsageLinkController(
            settings: settings,
            settingsURL: environment.claudeSettingsURL,
            executableURL: environment.hookExecutableURL,
            appURL: environment.appURL,
            reportBroken: { claudeModule()?.isUsageLinkBroken = $0 }
        )
        window = NSWindow(
            contentRect: CGRect(origin: .zero, size: SettingsStyle.windowSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "TopNoty 설정"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(
            rootView: SettingsView(
                settings: settings,
                hook: hook,
                loginItem: loginItem,
                usageLink: usageLink,
                environment: environment,
                claudeModule: claudeModule
            )
        )
        hosting.sizingOptions = []
        window.contentView = hosting
        // A full-size content view spans the title bar, so the frame itself is the layout size.
        window.setFrame(CGRect(origin: .zero, size: SettingsStyle.windowSize), display: false)
        window.center()
    }

    func show() {
        hook.refresh()
        loginItem.refresh()
        usageLink.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
        /// Renders the window's own views to a PNG; needs no screen-recording permission.
        func snapshot(to url: URL) {
            Task { @MainActor [window] in
                do {
                    try await Task.sleep(for: .milliseconds(500))
                } catch {
                    return
                }
                guard let view = window.contentView,
                    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else {
                    print("settings snapshot failed: no content view")
                    return
                }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                do {
                    try bitmap.representation(using: .png, properties: [:])?.write(to: url)
                    print("settings snapshot: \(url.path(percentEncoded: false))")
                } catch {
                    print("settings snapshot failed: \(error.localizedDescription)")
                }
            }
        }
    #endif
}
