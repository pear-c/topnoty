import Foundation

/// One row of the limits block. `percent` is nil once the window's reset time has passed.
struct LimitRow: Equatable, Identifiable {
    let name: String
    let percent: Int?
    let resetText: String

    var id: String { name }
}

/// The 188 × 40 block under the session list (mockup `Usage.dc.html`).
enum LimitsBlock: Equatable {
    case hidden
    case unlinked
    case waiting
    case noSubscription
    case windows([LimitRow])

    static let highPercent = 80

    var message: String? {
        switch self {
        case .unlinked: "연결 풀림 · 설정에서 다시 연결"
        case .waiting: "한도 · 터미널 claude 응답 뒤 표시"
        case .noSubscription: "한도 정보 없음 · Pro · Max 전용"
        case .hidden, .windows: nil
        }
    }

    static func make(isLinked: Bool, isBroken: Bool, usage: UsageState, now: Date) -> LimitsBlock {
        guard isLinked else { return .hidden }
        if isBroken { return .unlinked }
        if usage.fiveHour == nil, usage.sevenDay == nil {
            return usage.hasResponseWithoutLimits ? .noSubscription : .waiting
        }
        return .windows([
            row(name: "5시간", usage.fiveHour, now: now),
            row(name: "7일", usage.sevenDay, now: now),
        ])
    }

    static func row(name: String, _ window: RateWindow?, now: Date) -> LimitRow {
        guard let window, window.resetsAt > now else {
            return LimitRow(name: name, percent: nil, resetText: "리셋됨")
        }
        return LimitRow(
            name: name,
            percent: UsageState.clampedPercent(window.usedPercent),
            resetText: remaining(until: window.resetsAt, now: now))
    }

    /// Coarse on purpose: the block has 34pt for it.
    static func remaining(until date: Date, now: Date) -> String {
        let minutes = max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        switch minutes {
        case ..<60: return "\(minutes)분"
        case ..<(24 * 60): return "\(minutes / 60)시간"
        default: return "\(minutes / (24 * 60))일"
        }
    }
}
