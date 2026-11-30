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
        static let batteryAlert = "batteryAlert"
        static let cpuAlert = "cpuAlert"
        static let memoryAlert = "memoryAlert"
        static let knownModules = "knownModules"
        static let showsUsageLimits = "showsUsageLimits"
    }

    /// Modules that existed before `knownModules` was stored (v0.1).
    static let legacyModules: Set<ModuleID> = [.player, .tray, .claude]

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
    public var batteryAlert: BatteryAlertSetting {
        didSet { defaults.set(batteryAlert.rawValue, forKey: Key.batteryAlert) }
    }
    public var cpuAlert: CPUAlertSetting {
        didSet { defaults.set(cpuAlert.rawValue, forKey: Key.cpuAlert) }
    }
    public var memoryAlert: MemoryAlertSetting {
        didSet { defaults.set(memoryAlert.rawValue, forKey: Key.memoryAlert) }
    }
    /// The user linked Claude Code's statusLine; the settings file itself is the truth.
    public var showsUsageLimits: Bool {
        didSet { defaults.set(showsUsageLimits, forKey: Key.showsUsageLimits) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        expandTrigger =
            defaults.string(forKey: Key.expandTrigger).flatMap(ExpandTrigger.init) ?? .hover
        displayScope = defaults.string(forKey: Key.displayScope).flatMap(DisplayScope.init) ?? .all
        enabledModules = Self.loadEnabledModules(defaults)
        accent = defaults.string(forKey: Key.accent).flatMap(AccentChoice.init) ?? .lime
        batteryAlert =
            (defaults.object(forKey: Key.batteryAlert) as? Int).flatMap(BatteryAlertSetting.init)
            ?? .standard
        cpuAlert =
            (defaults.object(forKey: Key.cpuAlert) as? Int).flatMap(CPUAlertSetting.init)
            ?? .standard
        memoryAlert =
            defaults.string(forKey: Key.memoryAlert).flatMap(MemoryAlertSetting.init) ?? .standard
        showsUsageLimits = defaults.bool(forKey: Key.showsUsageLimits)
    }

    /// Modules added in a later version start enabled even when an older set was stored.
    private static func loadEnabledModules(_ defaults: UserDefaults) -> Set<ModuleID> {
        let all = Set(ModuleID.allCases)
        let known =
            defaults.stringArray(forKey: Key.knownModules).map { Set($0.compactMap(ModuleID.init)) }
            ?? legacyModules
        defaults.set(ModuleID.allCases.map(\.rawValue), forKey: Key.knownModules)
        guard let stored = defaults.stringArray(forKey: Key.enabledModules) else { return all }
        let added = all.subtracting(known)
        guard !added.isEmpty else { return Set(stored.compactMap(ModuleID.init)) }
        let enabled = Set(stored.compactMap(ModuleID.init)).union(added)
        defaults.set(enabled.map(\.rawValue).sorted(), forKey: Key.enabledModules)
        return enabled
    }

    public func resetSystemAlerts() {
        batteryAlert = .standard
        cpuAlert = .standard
        memoryAlert = .standard
    }
}
