import SwiftUI
import TopNotyCore

struct PromptChip: View {
    let accent: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(NotchColor.surface1)
            .frame(
                width: NotchMetrics.liveLeadingSize.width,
                height: NotchMetrics.liveLeadingSize.height
            )
            .overlay {
                Image(systemName: "apple.terminal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .accessibilityHidden(true)
    }
}

enum WaitingCount: Equatable {
    case approvals(Int)
    case questions(Int)

    var text: String {
        switch self {
        case .approvals(let count): "승인 \(count)"
        case .questions(let count): "질문 \(count)"
        }
    }

    var accessibilityText: String {
        switch self {
        case .approvals(let count): "승인 대기 \(count)건"
        case .questions(let count): "답변 대기 질문 \(count)건"
        }
    }
}

struct WaitingCountPill: View {
    let waiting: WaitingCount
    let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            AccentPill(text: waiting.text, accent: accent)
                .opacity(reduceMotion ? 1 : BlinkCurve.opacity(at: context.date))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(waiting.accessibilityText)
    }
}

/// Mockup `topnoty-pulse`: opacity 1 → 0.5 → 1 over one period, eased at both ends.
enum BlinkCurve {
    static let minimumOpacity = 0.5

    static func opacity(at date: Date) -> Double {
        let period = NotchTiming.badgeBlinkPeriod
        let phase =
            date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        let depth = (1 - cos(2 * .pi * phase)) / 2
        return 1 - (1 - minimumOpacity) * depth
    }
}

struct AccentPill: View {
    let text: String
    let accent: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(NotchColor.onAccent)
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(Capsule().fill(accent))
    }
}
