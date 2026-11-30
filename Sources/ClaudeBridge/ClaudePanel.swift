import ClaudeProtocol
import SwiftUI
import TopNotyCore

struct ClaudePanel: View {
    static let cardWidth: CGFloat = 380
    static let sessionsWidth: CGFloat = 188
    static let maximumSessionRows = 2

    let module: ClaudeModule

    private var accent: Color { module.settings.accent.color }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            card
                .frame(width: Self.cardWidth, height: NotchMetrics.panelSize.height)
            SessionColumn(
                rows: Array(module.sessionRows.prefix(Self.maximumSessionRows)),
                selectedSessionID: module.displayedCard.sessionID,
                accent: accent
            ) { module.selectSession(id: $0) }
            .frame(
                width: Self.sessionsWidth, height: NotchMetrics.panelSize.height,
                alignment: .topLeading)
        }
        .frame(width: NotchMetrics.panelSize.width, height: NotchMetrics.panelSize.height)
        .foregroundStyle(NotchColor.text1)
    }

    private var card: some View {
        Group {
            switch module.displayedCard {
            case .decided(let decided):
                DecidedView(decided: decided, accent: accent)
            case .approval(let request, let position):
                RequestView(
                    request: request, position: position, accent: accent,
                    isArmed: module.armedRequestID == request.id,
                    step: { module.showAdjacent($0) },
                    decide: { module.decide(id: request.id, $0) })
            case .question(let question, let position):
                QuestionView(
                    card: question, position: position, accent: accent,
                    step: { module.showAdjacent($0) },
                    dismiss: { module.dismissQuestion(id: question.id) })
            case .empty:
                EmptyRequestView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(NotchColor.surface1))
    }
}

private struct RequestView: View {
    let request: ApprovalRequest
    let position: QueuePosition
    let accent: Color
    let isArmed: Bool
    let step: (Int) -> Void
    let decide: (Decision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(
                title: "승인 요청", position: position, projectName: request.projectName,
                receivedAt: request.receivedAt, accent: accent, step: step)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 4) {
                Text(request.toolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColor.text3)
                Text(request.summary)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10).fill(NotchColor.background))
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                DecisionButton(title: "허용", weight: .bold, fill: accent, text: NotchColor.onAccent)
                {
                    decide(.allow)
                }
                DecisionButton(
                    title: "거부", weight: .semibold, fill: NotchColor.surface2,
                    text: NotchColor.text1
                ) {
                    decide(.deny)
                }
            }
            .disabled(!isArmed)
        }
    }
}

private struct DecisionButton: View {
    let title: String
    let weight: Font.Weight
    let fill: Color
    let text: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: weight))
                .foregroundStyle(text)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10).fill(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct DecidedView: View {
    let decided: DecidedRequest
    let accent: Color

    private var isAllowed: Bool { decided.decision == .allow }

    var body: some View {
        VStack(spacing: 6) {
            Circle()
                .fill(NotchColor.surface2)
                .frame(width: 32, height: 32)
                .overlay {
                    Image(systemName: isAllowed ? "checkmark" : "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isAllowed ? accent : NotchColor.text1)
                }
                .accessibilityHidden(true)
            Text(isAllowed ? "허용했습니다" : "거부했습니다")
                .font(.system(size: 14, weight: .semibold))
            Text("\(decided.request.projectName) · \(decided.request.summary)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(NotchColor.text2)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

private struct EmptyRequestView: View {
    var body: some View {
        VStack(spacing: 4) {
            Text("대기 중인 승인 요청이 없습니다")
                .font(.system(size: 13, weight: .semibold))
            Text("Claude Code 가 권한을 물으면 여기에 표시됩니다")
                .font(.system(size: 12))
                .foregroundStyle(NotchColor.text2)
        }
    }
}

private struct SessionColumn: View {
    let rows: [SessionRowModel]
    let selectedSessionID: String?
    let accent: Color
    let select: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("세션")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NotchColor.text3)
                .frame(height: 16)
            ForEach(rows) { row in
                let isSelected = row.id == selectedSessionID && row.status.hasPendingItem
                if row.status.hasPendingItem {
                    Button {
                        select(row.id)
                    } label: {
                        SessionRow(row: row, isSelected: isSelected, accent: accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                } else {
                    SessionRow(row: row, isSelected: false, accent: accent)
                }
            }
        }
    }
}

private struct SessionRow: View {
    let row: SessionRowModel
    let isSelected: Bool
    let accent: Color

    private var session: ClaudeSession { row.session }
    private var status: SessionStatus { row.status }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if status.isActive {
                    Circle().fill(accent)
                } else {
                    Circle().strokeBorder(NotchColor.text3, lineWidth: 1.5)
                }
            }
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
            Text(session.projectName)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(status.label)
                .font(.system(size: 11))
                .foregroundStyle(NotchColor.text2)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isSelected ? NotchColor.surface2 : NotchColor.surface1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
