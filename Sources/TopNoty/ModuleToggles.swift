import TopNotyCore

/// One settable flag per module so the settings view binds with `@Bindable` key paths.
extension TopNotySettings {
    var isPlayerEnabled: Bool {
        get { isEnabled(.player) }
        set { setEnabled(.player, newValue) }
    }

    var isTrayEnabled: Bool {
        get { isEnabled(.tray) }
        set { setEnabled(.tray, newValue) }
    }

    var isClaudeEnabled: Bool {
        get { isEnabled(.claude) }
        set { setEnabled(.claude, newValue) }
    }

    var isSystemEnabled: Bool {
        get { isEnabled(.system) }
        set { setEnabled(.system, newValue) }
    }

    static func enabledKeyPath(for id: ModuleID) -> ReferenceWritableKeyPath<TopNotySettings, Bool>
    {
        switch id {
        case .player: \.isPlayerEnabled
        case .tray: \.isTrayEnabled
        case .claude: \.isClaudeEnabled
        case .system: \.isSystemEnabled
        }
    }

    private func isEnabled(_ id: ModuleID) -> Bool {
        enabledModules.contains(id)
    }

    private func setEnabled(_ id: ModuleID, _ isOn: Bool) {
        enabledModules = isOn ? enabledModules.union([id]) : enabledModules.subtracting([id])
    }
}
