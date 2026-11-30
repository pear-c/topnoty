import SwiftUI
import TopNotyCore

/// Read-only card for AskUserQuestion: the answer is given in the terminal, never here.
struct QuestionView: View {
    static let answerHint = "터미널에서 답하세요"

    let card: QuestionCard
    let accent: Color
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                AccentPill(text: "질문", accent: accent)
                Text(card.projectName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(RelativeAge.label(since: card.receivedAt, now: context.date))
                        .font(.system(size: 11))
                        .foregroundStyle(NotchColor.text3)
                }
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchColor.text3)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("질문 카드 닫기")
            }
            Spacer(minLength: 0)
            questionBox
            Spacer(minLength: 0)
            if card.question != nil {
                OptionChips(labels: card.optionLabels)
                Spacer(minLength: 0)
                Text(Self.answerHint)
                    .font(.system(size: 12))
                    .foregroundStyle(NotchColor.text2)
            }
        }
    }

    private var questionBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(card.header ?? card.toolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColor.text3)
                    .lineLimit(1)
                if card.additionalQuestionCount > 0 {
                    Text("외 \(card.additionalQuestionCount)개")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchColor.text3)
                }
            }
            Text(card.question ?? Self.answerHint)
                .font(.system(size: 12, weight: card.question == nil ? .regular : .semibold))
                .foregroundStyle(card.question == nil ? NotchColor.text2 : NotchColor.text1)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(NotchColor.background))
    }
}

private struct OptionChips: View {
    let labels: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColor.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 8)
                    .frame(height: 18)
                    .background(Capsule().fill(NotchColor.surface2))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("선택지 " + labels.joined(separator: ", "))
    }
}
