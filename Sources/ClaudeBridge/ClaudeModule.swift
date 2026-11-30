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
    static let logger = Logger(subsystem: "io.github.pear-c.topnoty", category: "ClaudeBridge")

    public let id = ModuleID.claude
    public let title = "Claude"
    public private(set) var approvals = ApprovalQueue()
    public private(set) var sessionList = SessionList()
    public private(set) var isListening = false

    @ObservationIgnored let settings: TopNotySettings
    @ObservationIgnored private let socketURL: URL
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var server: BridgeServer?
    @ObservationIgnored private var pruneTask: Task<Void, Never>?
    @ObservationIgnored private var decisionTask: Task<Void, Never>?

    public init(
        settings: TopNotySettings,
        socketURL: URL = BridgePaths.defaultSocketURL,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.settings = settings
        self.socketURL = socketURL
        self.clock = clock
    }

    public var hasBadge: Bool { approvals.count > 0 }

    public var liveActivity: LiveActivity? {
        guard approvals.count > 0 else { return nil }
        let accent = settings.accent.color
        return LiveActivity(
            id: .claude,
            priority: LiveActivityPriority.claudeApproval,
            leading: AnyView(PromptChip(accent: accent)),
            trailing: AnyView(ApprovalCountPill(count: approvals.count, accent: accent))
        )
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
        decisionTask?.cancel()
        decisionTask = nil
        server?.stop()
        server = nil
        isListening = false
        approvals = ApprovalQueue()
    }

    public func decideCurrent(_ decision: Decision) {
        guard let request = approvals.current,
            approvals.decide(id: request.id, decision, at: clock()) != nil
        else { return }
        server?.reply(id: request.id, decision: decision)
        decisionTask?.cancel()
        decisionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ApprovalQueue.decisionDisplay))
            guard !Task.isCancelled else { return }
            self?.approvals.clearDecision()
        }
    }

    func receive(_ incoming: BridgeIncoming) {
        let now = clock()
        switch incoming {
        case .permission(let id, let payload):
            guard let request = HookPayload.approvalRequest(id: id, payload: payload, now: now)
            else {
                server?.release(id: id)
                return
            }
            approvals.enqueue(request)
            HookPayload.event(payload: payload).map { sessionList.apply($0, at: now) }
        case .event(let payload):
            guard let event = HookPayload.event(payload: payload) else { return }
            sessionList.apply(event, at: now)
            releaseAnswered(by: event)
        case .cancelled(let id):
            approvals.remove(id: id)
        }
    }

    /// Requests answered elsewhere (usually the terminal prompt) leave the notch without a reply.
    private func releaseAnswered(by event: HookEvent) {
        switch event.name {
        case .postToolUse:
            approvals.resolveAfterToolUse(event).map { server?.release(id: $0.id) }
        case .userPromptSubmit, .stop, .sessionEnd:
            for request in approvals.removeAll(sessionID: event.sessionID) {
                server?.release(id: request.id)
            }
        case .sessionStart, .permissionRequest:
            break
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
