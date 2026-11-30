import Foundation

enum SessionStatus: Equatable {
    case awaitingApproval(Int)
    case awaitingAnswer
    case running
    case waitingForInput

    init(session: ClaudeSession, pendingRequestCount: Int, hasPendingQuestion: Bool = false) {
        if pendingRequestCount > 0 {
            self = .awaitingApproval(pendingRequestCount)
        } else if hasPendingQuestion {
            self = .awaitingAnswer
        } else {
            self = session.activity == .running ? .running : .waitingForInput
        }
    }

    var label: String {
        switch self {
        case .awaitingApproval(let count): "승인 대기 \(count)"
        case .awaitingAnswer: "답변 대기"
        case .running: "실행 중"
        case .waitingForInput: "입력 대기"
        }
    }

    var isActive: Bool { self != .waitingForInput }

    /// Rows that need the user sort first when the list is cut to two rows.
    var rank: Int {
        switch self {
        case .awaitingApproval: 0
        case .awaitingAnswer: 1
        case .running: 2
        case .waitingForInput: 3
        }
    }

    var hasPendingItem: Bool { rank <= 1 }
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
