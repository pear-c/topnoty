import SwiftUI
import TopNotyCore

/// «승인 요청 1/2 · 세션» with ‹ › when more than one item waits. One item looks as before.
struct CardHeader: View {
    let title: String
    let position: QueuePosition
    let projectName: String
    let receivedAt: Date
    let accent: Color
    let step: (Int) -> Void
    var dismiss: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            AccentPill(
                text: position.hasMany ? "\(title) \(position.label)" : title, accent: accent)
            Text(projectName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(RelativeAge.label(since: receivedAt, now: context.date))
                    .font(.system(size: 11))
                    .foregroundStyle(NotchColor.text3)
            }
            if position.hasMany {
                HeaderIconButton(symbol: "chevron.left", label: "이전 요청") { step(-1) }
                    .disabled(!position.hasPrevious)
                HeaderIconButton(symbol: "chevron.right", label: "다음 요청") { step(1) }
                    .disabled(!position.hasNext)
            }
            if let dismiss {
                HeaderIconButton(symbol: "xmark", label: "질문 카드 닫기", action: dismiss)
            }
        }
    }
}

struct HeaderIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isEnabled ? NotchColor.text2 : NotchColor.surface2)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
