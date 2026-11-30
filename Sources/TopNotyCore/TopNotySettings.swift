import Foundation
import Observation

public enum ExpandTrigger: String, Sendable, CaseIterable {
    case hover, click
}

public enum DisplayScope: String, Sendable, CaseIterable {
    case all, builtInOnly
}

public enum AccentChoice: String, Sendable, CaseIterable {
    case lime = "C8E64A"
    case orange = "FF9F0A"
    case sky = "64D2FF"
    case pink = "FF8FB1"
}

@MainActor
@Observable
public final class TopNotySettings {
    private enum Key {
        static let launchAtLogin = "launchAtLogin"
        static let expandTrigger = "expandTrigger"
        static let displayScope = "displayScope"
        static let enabledModules = "enabledModules"
        static let accent = "accent"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Key.launchAtLogin) }
    }
    public var expandTrigger: ExpandTrigger {
        didSet { defaults.set(expandTrigger.rawValue, forKey: Key.expandTrigger) }
    }
    public var displayScope: DisplayScope {
        didSet { defaults.set(displayScope.rawValue, forKey: Key.displayScope) }
    }
    public var enabledModules: Set<ModuleID> {
        didSet { defaults.set(enabledModules.map(\.rawValue).sorted(), forKey: Key.enabledModules) }
    }
    public var accent: AccentChoice {
        didSet { defaults.set(accent.rawValue, forKey: Key.accent) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        expandTrigger =
            defaults.string(forKey: Key.expandTrigger).flatMap(ExpandTrigger.init) ?? .hover
        displayScope = defaults.string(forKey: Key.displayScope).flatMap(DisplayScope.init) ?? .all
        enabledModules =
            defaults.stringArray(forKey: Key.enabledModules)
            .map { Set($0.compactMap(ModuleID.init)) } ?? Set(ModuleID.allCases)
        accent = defaults.string(forKey: Key.accent).flatMap(AccentChoice.init) ?? .lime
    }
}
