import Foundation

protocol SessionScoped: Identifiable where ID == String {
    var sessionID: String { get }
}

extension ApprovalRequest: SessionScoped {}
extension QuestionCard: SessionScoped {}

/// Which item of a queue the panel shows. When that item leaves, the session's next item takes
/// its place, then the front of the queue.
struct SelectionCursor: Equatable {
    private(set) var selectedID: String?
    private(set) var sessionID: String?

    func pick<Item: SessionScoped>(from items: [Item]) -> Item? {
        if let selectedID, let selected = items.first(where: { $0.id == selectedID }) {
            return selected
        }
        if let sessionID, let sameSession = items.first(where: { $0.sessionID == sessionID }) {
            return sameSession
        }
        return items.first
    }

    /// Stores what `pick` chose, keeping the old session when the queue is empty.
    mutating func settle<Item: SessionScoped>(on items: [Item]) {
        guard let picked = pick(from: items) else {
            selectedID = nil
            return
        }
        select(picked)
    }

    mutating func select<Item: SessionScoped>(_ item: Item) {
        selectedID = item.id
        sessionID = item.sessionID
    }

    /// Moves within the queue without wrapping; returns false at either end.
    @discardableResult
    mutating func step<Item: SessionScoped>(by offset: Int, in items: [Item]) -> Bool {
        guard let current = pick(from: items),
            let index = items.firstIndex(where: { $0.id == current.id }),
            items.indices.contains(index + offset)
        else { return false }
        select(items[index + offset])
        return true
    }

    func position<Item: SessionScoped>(in items: [Item]) -> QueuePosition? {
        guard let current = pick(from: items),
            let index = items.firstIndex(where: { $0.id == current.id })
        else { return nil }
        return QueuePosition(index: index, count: items.count)
    }
}

struct QueuePosition: Equatable {
    let index: Int
    let count: Int

    var hasMany: Bool { count > 1 }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index < count - 1 }
    /// «1/2»; empty for a single item so the header stays as before.
    var label: String { hasMany ? "\(index + 1)/\(count)" : "" }
}

enum DisplayedCard: Equatable {
    case decided(DecidedRequest)
    case approval(ApprovalRequest, QueuePosition)
    case question(QuestionCard, QueuePosition)
    case empty

    var sessionID: String? {
        switch self {
        case .decided(let decided): decided.request.sessionID
        case .approval(let request, _): request.sessionID
        case .question(let card, _): card.sessionID
        case .empty: nil
        }
    }

    var approvalID: String? {
        if case .approval(let request, _) = self { return request.id }
        return nil
    }
}

/// One session row, ordered so the sessions that need the user come first.
struct SessionRowModel: Equatable, Identifiable {
    let session: ClaudeSession
    let status: SessionStatus

    var id: String { session.id }

    static func rows(
        sessions: [ClaudeSession], approvals: [ApprovalRequest], questions: [QuestionCard]
    ) -> [SessionRowModel] {
        let rows = sessions.map { session in
            SessionRowModel(
                session: session,
                status: SessionStatus(
                    session: session,
                    pendingRequestCount: approvals.filter { $0.sessionID == session.id }.count,
                    hasPendingQuestion: questions.contains { $0.sessionID == session.id }))
        }
        return rows.sorted { lhs, rhs in
            if lhs.status.rank != rhs.status.rank { return lhs.status.rank < rhs.status.rank }
            return lhs.session.lastSeen > rhs.session.lastSeen
        }
    }
}
