import AppKit

/// Menu bar item with the two app-level commands: settings and quit.
@MainActor
final class StatusMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let openSettings: @MainActor () -> Void

    init(openSettings: @escaping @MainActor () -> Void) {
        self.openSettings = openSettings
        super.init()
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "TopNoty"
        )
        item.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = NSMenuItem(
            title: "설정…", action: #selector(settingsChosen), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "TopNoty 종료",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        return menu
    }

    @objc private func settingsChosen() {
        openSettings()
    }
}
