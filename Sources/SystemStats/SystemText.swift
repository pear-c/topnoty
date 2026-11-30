import Foundation

/// Strings shown in the system panel and the collapsed alert, kept pure for tests.
public enum SystemText {
    static let placeholder = "—"
    static let measuring = "측정 중"
    private static let kibibyte = 1024.0

    public static func percent(_ value: Double?) -> String {
        guard let value else { return placeholder }
        return "\(Int(value.rounded()))%"
    }

    public static func rate(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return measuring }
        let value = max(0, bytesPerSecond)
        let mega = kibibyte * kibibyte
        if value < kibibyte { return "\(Int(value)) B/s" }
        if value < mega { return "\(Int((value / kibibyte).rounded())) KB/s" }
        if value < mega * kibibyte { return String(format: "%.1f MB/s", value / mega) }
        return String(format: "%.1f GB/s", value / (mega * kibibyte))
    }

    public static func pressure(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: "보통"
        case .warning: "경고"
        case .critical: "위험"
        }
    }

    public static func memoryDetail(_ usage: MemoryUsage?, pressure: MemoryPressure) -> String {
        guard let usage else { return placeholder }
        let gibibyte = kibibyte * kibibyte * kibibyte
        let used = String(format: "%.1f", Double(usage.usedBytes) / gibibyte)
        let total = Int((Double(usage.totalBytes) / gibibyte).rounded())
        return "\(used) / \(total) GB · 압박 \(Self.pressure(pressure))"
    }

    public static func cpuDetail(_ usage: CPUUsage?) -> String {
        guard let usage else { return placeholder }
        return "사용자 \(Int(usage.user.rounded())) · 시스템 \(Int(usage.system.rounded()))"
    }

    public static func batteryDetail(_ battery: BatteryReading) -> String {
        if battery.isCharging { return "충전 중" }
        if battery.isOnExternalPower { return "전원 연결됨" }
        guard let minutes = battery.minutesToEmpty else { return "남은 시간 계산 중" }
        return String(format: "약 %d:%02d 남음", minutes / 60, minutes % 60)
    }

    public static func batterySource(_ battery: BatteryReading) -> String {
        battery.isOnExternalPower ? "전원 어댑터" : "배터리 사용 중"
    }

    public static func badge(_ alert: SystemAlert, pressure: MemoryPressure) -> String {
        switch alert {
        case .cpu: "높음"
        case .memory: Self.pressure(max(pressure, .warning))
        case .battery: "낮음"
        }
    }

    public static func liveText(_ alert: SystemAlert, snapshot: SystemSnapshot) -> String {
        switch alert {
        case .cpu: "CPU \(percent(snapshot.cpu?.total))"
        case .memory: "메모리 압박"
        case .battery: "배터리 \(percent(snapshot.battery.map { Double($0.percent) }))"
        }
    }

    public static func batterySymbol(_ percent: Int?) -> String {
        guard let percent else { return "battery.100percent" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
