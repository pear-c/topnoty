import AppKit
import TopNotyCore

struct ScreenDescriptor: Equatable {
    let displayID: CGDirectDisplayID
    let isBuiltIn: Bool
    let metrics: ScreenMetrics
}

enum ScreenSelection {
    static func select(_ screens: [ScreenDescriptor], scope: DisplayScope) -> [ScreenDescriptor] {
        switch scope {
        case .all: screens
        case .builtInOnly: screens.filter(\.isBuiltIn)
        }
    }

    /// Controllers whose screen is unchanged survive a reconfiguration; the rest are rebuilt.
    static func plan(
        current: [ScreenDescriptor],
        wanted: [ScreenDescriptor]
    ) -> (keep: [ScreenDescriptor], remove: [ScreenDescriptor], add: [ScreenDescriptor]) {
        let keep = current.filter(wanted.contains)
        let remove = current.filter { !wanted.contains($0) }
        let add = wanted.filter { !current.contains($0) }
        return (keep, remove, add)
    }
}

extension ScreenDescriptor {
    @MainActor
    init?(screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        let displayID = CGDirectDisplayID(number.uint32Value)
        self.init(
            displayID: displayID,
            isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
            metrics: ScreenMetrics(
                frame: screen.frame,
                safeAreaTop: screen.safeAreaInsets.top,
                auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
                auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width
            )
        )
    }

    @MainActor
    static func current() -> [ScreenDescriptor] {
        NSScreen.screens.compactMap(ScreenDescriptor.init(screen:))
    }
}
