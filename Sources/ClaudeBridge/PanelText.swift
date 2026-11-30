import Foundation

enum SessionStatus: Equatable {
    case awaitingApproval
    case awaitingAnswer
    case running
    case waitingForInput

    init(session: ClaudeSession, hasPendingRequest: Bool, hasPendingQuestion: Bool = false) {
        if hasPendingRequest {
            self = .awaitingApproval
        } else if hasPendingQuestion {
            self = .awaitingAnswer
        } else {
            self = session.activity == .running ? .running : .waitingForInput
        }
    }

    var label: String {
        switch self {
        case .awaitingApproval: "승인 대기"
        case .awaitingAnswer: "답변 대기"
        case .running: "실행 중"
        case .waitingForInput: "입력 대기"
        }
    }

    var isActive: Bool { self != .waitingForInput }
}

enum RelativeAge {
    static func label(since start: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        switch seconds {
        case ..<60: return "방금"
        case ..<3600: return "\(seconds / 60)분 전"
        default: return "\(seconds / 3600)시간 전"
        }
    }
}
