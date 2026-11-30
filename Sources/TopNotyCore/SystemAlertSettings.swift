public enum BatteryAlertSetting: Int, Sendable, CaseIterable {
    case off = 0
    case below10 = 10
    case below20 = 20
    case below30 = 30

    public static let standard = BatteryAlertSetting.below20
}

public enum CPUAlertSetting: Int, Sendable, CaseIterable {
    case off = 0
    case atLeast70 = 70
    case atLeast80 = 80
    case atLeast90 = 90

    public static let standard = CPUAlertSetting.atLeast80
}

public enum MemoryAlertSetting: String, Sendable, CaseIterable {
    case off, warning, critical

    public static let standard = MemoryAlertSetting.warning
}
