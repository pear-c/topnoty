import ClaudeProtocol
import Foundation
import Testing
import TopNotyCore

@testable import ClaudeBridge

@MainActor
@Suite struct ClaudeModuleTests {
    let defaults: UserDefaults
    let settings: TopNotySettings
    let clock = TestClock()

    init() {
        defaults = UserDefaults(suiteName: "topnoty-claude-tests-\(UUID().uuidString)")!
        settings = TopNotySettings(defaults: defaults)
    }

    @Test func pendingRequestRaisesLiveActivityAndBadge() {
        let module = ClaudeModule(settings: settings)
        #expect(module.liveActivity == nil)
        #expect(!module.hasBadge)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        let activity = module.liveActivity
        #expect(activity?.id == .claude)
        #expect(activity?.priority == 200)
        #expect(module.hasBadge)
        #expect(module.sessionList.sessions.first?.activity == .running)
    }

    @Test func decisionShowsThenClears() async {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "a", .deny)
        #expect(module.approvals.lastDecision?.decision == .deny)
        #expect(module.liveActivity == nil)
        try? await Task.sleep(for: .seconds(ApprovalQueue.decisionDisplay + 0.3))
        #expect(module.approvals.lastDecision == nil)
    }

    @Test func clickRightAfterRequestAppearsIsIgnored() {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        clock.advance(by: ClaudeModule.armDelay - 0.1)
        module.decide(id: "a", .allow)
        #expect(module.approvals.current?.id == "a")
        #expect(module.approvals.lastDecision == nil)
        clock.advance(by: 0.1)
        module.decide(id: "a", .allow)
        #expect(module.approvals.lastDecision?.request.id == "a")
    }

    @Test func nextRequestIsRearmedAfterDecisionDisplay() async {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        module.receive(.permission(id: "b", payload: Fixture.permissionPayload()))
        clock.advance(by: 1)
        module.decide(id: "a", .allow)
        clock.advance(by: ApprovalQueue.decisionDisplay)
        try? await Task.sleep(for: .seconds(ApprovalQueue.decisionDisplay + 0.2))
        #expect(module.approvals.lastDecision == nil)
        module.decide(id: "b", .allow)
        #expect(module.approvals.current?.id == "b")
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "b", .allow)
        #expect(module.approvals.count == 0)
    }

    @Test func staleIDNeverDecidesTheNextRequest() {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        module.receive(.permission(id: "b", payload: Fixture.permissionPayload(tool: "Edit")))
        clock.advance(by: 1)
        module.receive(.cancelled(id: "a"))
        clock.advance(by: 1)
        module.decide(id: "a", .allow)
        #expect(module.approvals.pending.map(\.id) == ["b"])
        #expect(module.approvals.lastDecision == nil)
    }

    @Test func armedRequestIDFollowsTheDelay() async {
        let module = ClaudeModule(settings: settings)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        #expect(module.armedRequestID == nil)
        try? await Task.sleep(for: .seconds(ClaudeModule.armDelay + 0.2))
        #expect(module.armedRequestID == "a")
    }

    @Test func cancelRemovesRequest() {
        let module = ClaudeModule(settings: settings)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        module.receive(.cancelled(id: "a"))
        #expect(module.approvals.count == 0)
    }

    @Test func postToolUseAndStopClearAnsweredRequests() {
        let module = ClaudeModule(settings: settings)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload()))
        module.receive(.permission(id: "b", payload: Fixture.permissionPayload(tool: "Edit")))
        let input = Fixture.permissionPayload()["tool_input"]
        module.receive(
            .event(payload: Fixture.eventPayload(.postToolUse, tool: "Bash", input: input)))
        #expect(module.approvals.pending.map(\.id) == ["b"])
        module.receive(.event(payload: Fixture.eventPayload(.stop)))
        #expect(module.approvals.count == 0)
        #expect(module.sessionList.sessions.first?.activity == .waitingForInput)
    }

    @Test func endToEndThroughSocket() async throws {
        let directory = try TemporaryDirectory()
        let module = ClaudeModule(settings: settings, socketURL: directory.socketURL)
        await module.start()
        defer { module.stop() }
        #expect(module.isListening)
        let client = HookClient(socketPath: directory.socketPath, permissionWait: 5)
        let input = Fixture.data(Fixture.permissionPayload())
        let run = Task.detached { await blocking { client.run(input: input) } }
        let deadline = Date(timeIntervalSinceNow: 5)
        while module.approvals.current == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(module.approvals.current?.summary == "swift build -c release")
        let id = try #require(module.approvals.current?.id)
        try await Task.sleep(for: .seconds(ClaudeModule.armDelay + 0.1))
        module.decide(id: id, .allow)
        #expect(await run.value == PermissionOutput.render(.allow))
    }
}
