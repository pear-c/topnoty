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
                sessions: Array(module.sessionList.sessions.prefix(Self.maximumSessionRows)),
                pendingSessionIDs: Set(module.approvals.pending.map(\.sessionID)),
                questionSessionIDs: Set(module.questions.cards.map(\.sessionID)),
                accent: accent
            )
            .frame(
                width: Self.sessionsWidth, height: NotchMetrics.panelSize.height,
                alignment: .topLeading)
        }
        .frame(width: NotchMetrics.panelSize.width, height: NotchMetrics.panelSize.height)
        .foregroundStyle(NotchColor.text1)
    }

    private var card: some View {
        Group {
            if let decided = module.approvals.lastDecision {
                DecidedView(decided: decided, accent: accent)
            } else if let request = module.approvals.current {
                RequestView(
                    request: request, accent: accent,
                    isArmed: module.armedRequestID == request.id
                ) { module.decide(id: request.id, $0) }
            } else if let question = module.questions.current {
                QuestionView(card: question, accent: accent) {
                    module.dismissQuestion(id: question.id)
                }
            } else {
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
    let accent: Color
    let isArmed: Bool
    let decide: (Decision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                AccentPill(text: "승인 요청", accent: accent)
                Text(request.projectName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(RelativeAge.label(since: request.receivedAt, now: context.date))
                        .font(.system(size: 11))
                        .foregroundStyle(NotchColor.text3)
                }
            }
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
    let sessions: [ClaudeSession]
    let pendingSessionIDs: Set<String>
    let questionSessionIDs: Set<String>
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("세션")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NotchColor.text3)
                .frame(height: 16)
            ForEach(sessions) { session in
                SessionRow(
                    session: session,
                    status: SessionStatus(
                        session: session,
                        hasPendingRequest: pendingSessionIDs.contains(session.id),
                        hasPendingQuestion: questionSessionIDs.contains(session.id)),
                    accent: accent
                )
            }
        }
    }
}

private struct SessionRow: View {
    let session: ClaudeSession
    let status: SessionStatus
    let accent: Color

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
        .background(RoundedRectangle(cornerRadius: 12).fill(NotchColor.surface1))
        .accessibilityElement(children: .combine)
    }
}
