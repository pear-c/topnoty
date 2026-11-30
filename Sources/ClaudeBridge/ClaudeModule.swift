import ClaudeProtocol
import Foundation
import OSLog
import Observation
import SwiftUI
import TopNotyCore

@MainActor
@Observable
public final class ClaudeModule: NotchModule {
    static let pruneInterval = Duration.seconds(5 * 60)
    /// Buttons stay inert this long after a request appears, so a click aimed at the previous
    /// one cannot land on it.
    public static let armDelay: TimeInterval = 0.4
    static let logger = Logger(subsystem: "io.github.pear-c.topnoty", category: "ClaudeBridge")

    public let id = ModuleID.claude
    public let title = "Claude"
    public private(set) var approvals = ApprovalQueue()
    public private(set) var questions = QuestionQueue()
    public private(set) var sessionList = SessionList()
    public private(set) var isListening = false
    public private(set) var usage = UsageState()
    /// Set by the settings window when it finds the statusLine wrapper gone; the app never
    /// reads Claude Code's settings on its own (I3).
    public var isUsageLinkBroken = false
    /// Drives the buttons' enabled look; `decide(id:_:)` re-checks with the clock.
    public private(set) var armedRequestID: String?
    private(set) var approvalCursor = SelectionCursor()
    private(set) var questionCursor = SelectionCursor()
    /// Set when the user picks a session that has only a question; approvals otherwise lead.
    /// A new approval or the picked question leaving clears it.
    private(set) var prefersQuestion = false

    @ObservationIgnored let settings: TopNotySettings
    @ObservationIgnored private let socketURL: URL
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var server: BridgeServer?
    @ObservationIgnored private var pruneTask: Task<Void, Never>?
    @ObservationIgnored private var decisionTask: Task<Void, Never>?
    @ObservationIgnored private var armTask: Task<Void, Never>?
    @ObservationIgnored private var presentedRequestID: String?
    @ObservationIgnored private var presentedSince = Date.distantPast
    @ObservationIgnored private let readTranscript: @Sendable (String) -> TranscriptUsage?
    @ObservationIgnored private var transcriptReads: Set<String> = []
    @ObservationIgnored private var transcriptRereads: Set<String> = []

    public init(
        settings: TopNotySettings,
        socketURL: URL = BridgePaths.defaultSocketURL,
        clock: @escaping @Sendable () -> Date = { Date() },
        readTranscript: @escaping @Sendable (String) -> TranscriptUsage? = {
            TranscriptReader.lastUsage(path: $0)
        }
    ) {
        self.settings = settings
        self.socketURL = socketURL
        self.clock = clock
        self.readTranscript = readTranscript
    }

    func limitsBlock(at now: Date) -> LimitsBlock {
        LimitsBlock.make(
            isLinked: settings.showsUsageLimits, isBroken: isUsageLinkBroken, usage: usage,
            now: now)
    }

    public var hasBadge: Bool { approvals.count > 0 || questions.count > 0 }

    /// Approvals outrank questions: only an approval can be acted on from the notch.
    var waitingCount: WaitingCount? {
        if approvals.count > 0 { return .approvals(approvals.count) }
        if questions.count > 0 { return .questions(questions.count) }
        return nil
    }

    public var liveActivity: LiveActivity? {
        guard let waiting = waitingCount else { return nil }
        let accent = settings.accent.color
        return LiveActivity(
            id: .claude,
            priority: LiveActivityPriority.claudeApproval,
            leading: AnyView(PromptChip(accent: accent)),
            trailing: AnyView(WaitingCountPill(waiting: waiting, accent: accent))
        )
    }

    /// Hides a question card from the notch; the terminal still waits for the answer.
    public func dismissQuestion(id: String) {
        questions.dismiss(id: id)
        refreshPresentation()
    }

    var displayedCard: DisplayedCard {
        if let decided = approvals.lastDecision { return .decided(decided) }
        let approval = approvalCursor.pick(from: approvals.pending)
        let question = questionCursor.pick(from: questions.cards)
        if let question, prefersQuestion || approval == nil,
            let position = questionCursor.position(in: questions.cards)
        {
            return .question(question, position)
        }
        if let approval, let position = approvalCursor.position(in: approvals.pending) {
            return .approval(approval, position)
        }
        return .empty
    }

    var sessionRows: [SessionRowModel] {
        SessionRowModel.rows(
            sessions: sessionList.sessions, approvals: approvals.pending, questions: questions.cards
        )
    }

    /// ‹ › on the card. Every switch goes through `refreshPresentation`, which re-arms.
    func showAdjacent(_ offset: Int) {
        switch displayedCard {
        case .approval:
            approvalCursor.step(by: offset, in: approvals.pending)
        case .question:
            questionCursor.step(by: offset, in: questions.cards)
        case .decided, .empty:
            return
        }
        refreshPresentation()
    }

    /// A session row: its oldest approval, else its oldest question; otherwise nothing happens.
    func selectSession(id sessionID: String) {
        if let request = approvals.pending.first(where: { $0.sessionID == sessionID }) {
            approvalCursor.select(request)
            prefersQuestion = false
        } else if let card = questions.cards.first(where: { $0.sessionID == sessionID }) {
            questionCursor.select(card)
            prefersQuestion = true
        } else {
            return
        }
        endDecisionDisplay()
        refreshPresentation()
    }

    /// An explicit pick replaces the «decided» view at once instead of waiting it out.
    private func endDecisionDisplay() {
        decisionTask?.cancel()
        decisionTask = nil
        approvals.clearDecision()
    }

    public func makePanel() -> AnyView {
        AnyView(ClaudePanel(module: self))
    }

    public func start() async {
        guard server == nil else { return }
        let server = BridgeServer(socketURL: socketURL) { [weak self] incoming in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.receive(incoming) }
            }
        }
        do {
            try server.start()
        } catch {
            Self.logger.error(
                "bridge socket unavailable: \(String(describing: error), privacy: .public)")
            return
        }
        self.server = server
        isListening = true
        startPruning()
    }

    public func stop() {
        pruneTask?.cancel()
        pruneTask = nil
        armTask?.cancel()
        armTask = nil
        decisionTask?.cancel()
        decisionTask = nil
        server?.stop()
        server = nil
        isListening = false
        approvals = ApprovalQueue()
        questions = QuestionQueue()
        refreshPresentation()
    }

    /// Decides the request the panel showed. A stale id (answered elsewhere, or replaced by the
    /// next request) or a click inside `armDelay` is ignored.
    public func decide(id: String, _ decision: Decision) {
        let now = clock()
        guard presentedRequestID == id, now.timeIntervalSince(presentedSince) >= Self.armDelay,
            approvals.decide(id: id, decision, at: now) != nil
        else {
            Self.logger.info("ignored decision for request \(id, privacy: .public)")
            return
        }
        server?.reply(id: id, decision: decision)
        refreshPresentation()
        decisionTask?.cancel()
        decisionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ApprovalQueue.decisionDisplay))
            guard !Task.isCancelled, let self else { return }
            self.approvals.clearDecision()
            self.refreshPresentation()
        }
    }

    func receive(_ incoming: BridgeIncoming) {
        let now = clock()
        switch incoming {
        case .permission(let id, let payload) where QuestionPayload.isQuestion(payload):
            // An older hook still waits on questions; pass at once and show the card instead.
            server?.release(id: id)
            receiveQuestion(payload, now: now)
        case .permission(let id, let payload):
            guard let request = HookPayload.approvalRequest(id: id, payload: payload, now: now)
            else {
                server?.release(id: id)
                return
            }
            approvals.enqueue(request)
            prefersQuestion = false
            HookPayload.event(payload: payload).map { sessionList.apply($0, at: now) }
        case .event(let payload) where QuestionPayload.isQuestion(payload):
            receiveQuestion(payload, now: now)
        case .event(let payload):
            guard let event = HookPayload.event(payload: payload) else { return }
            sessionList.apply(event, at: now)
            releaseAnswered(by: event)
            trackContext(after: event)
        case .status(let payload):
            usage.applyStatus(payload)
        case .cancelled(let id):
            approvals.remove(id: id)
        }
        refreshPresentation()
    }

    private func receiveQuestion(_ payload: JSONValue, now: Date) {
        let id = UUID().uuidString.lowercased()
        guard let card = QuestionPayload.card(id: id, payload: payload, now: now) else {
            Self.logger.info("ignored question event without session or tool name")
            return
        }
        questions.enqueue(card)
        HookPayload.event(payload: payload).map { sessionList.apply($0, at: now) }
    }

    private func refreshPresentation() {
        // The picked question is gone: fall back to approvals first rather than to another one.
        if let picked = questionCursor.selectedID,
            !questions.cards.contains(where: { $0.id == picked })
        {
            prefersQuestion = false
        }
        approvalCursor.settle(on: approvals.pending)
        questionCursor.settle(on: questions.cards)
        let shown = displayedCard.approvalID
        guard shown != presentedRequestID else { return }
        presentedRequestID = shown
        presentedSince = clock()
        armedRequestID = nil
        armTask?.cancel()
        guard let shown else { return }
        armTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.armDelay))
            guard !Task.isCancelled, let self, self.presentedRequestID == shown else { return }
            self.armedRequestID = shown
        }
    }

    /// Requests answered elsewhere (usually the terminal prompt) leave the notch without a reply.
    private func releaseAnswered(by event: HookEvent) {
        switch event.name {
        case .postToolUse where ClaudeProtocol.isQuestionTool(event.toolName):
            questions.resolveAfterToolUse(event)
        case .postToolUse:
            approvals.resolveAfterToolUse(event).map { server?.release(id: $0.id) }
        case .userPromptSubmit, .stop, .sessionEnd:
            questions.removeAll(sessionID: event.sessionID)
            for request in approvals.removeAll(sessionID: event.sessionID) {
                server?.release(id: request.id)
            }
        case .sessionStart, .permissionRequest:
            break
        }
    }

    /// Transcripts are read off the main actor; a session gets one read at a time, and an event
    /// that arrives during it asks for one more read afterwards.
    private func trackContext(after event: HookEvent) {
        switch event.name {
        case .sessionEnd:
            usage.removeSession(id: event.sessionID)
        case .sessionStart, .stop, .postToolUse:
            guard let path = event.transcriptPath else { return }
            readContext(sessionID: event.sessionID, path: path)
        case .userPromptSubmit, .permissionRequest:
            break
        }
    }

    private func readContext(sessionID: String, path: String) {
        guard transcriptReads.insert(sessionID).inserted else {
            transcriptRereads.insert(sessionID)
            return
        }
        let read = readTranscript
        Task.detached(priority: .utility) { [weak self] in
            let result = read(path)
            await self?.finishContextRead(sessionID: sessionID, path: path, result: result)
        }
    }

    private func finishContextRead(sessionID: String, path: String, result: TranscriptUsage?) {
        transcriptReads.remove(sessionID)
        if let result, sessionList.sessions.contains(where: { $0.id == sessionID }) {
            usage.applyTranscript(sessionID: sessionID, usage: result)
        }
        if transcriptRereads.remove(sessionID) != nil {
            readContext(sessionID: sessionID, path: path)
        }
    }

    private func startPruning() {
        pruneTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pruneInterval)
                guard let self else { return }
                self.sessionList.pruneStale(at: self.clock())
            }
        }
    }
}
