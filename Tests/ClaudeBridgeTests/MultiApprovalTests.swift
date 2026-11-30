import ClaudeProtocol
import Foundation
import Testing
import TopNotyCore

@testable import ClaudeBridge

@MainActor
@Suite struct MultiApprovalTests {
    let clock = TestClock()
    let settings = TopNotySettings(
        defaults: UserDefaults(suiteName: "topnoty-multi-tests-\(UUID().uuidString)")!)

    func module(_ requests: [(id: String, session: String)]) -> ClaudeModule {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        for request in requests {
            module.receive(
                .permission(
                    id: request.id,
                    payload: Fixture.permissionPayload(
                        session: request.session, cwd: "/Users/me/\(request.session)")))
        }
        return module
    }

    func shown(_ module: ClaudeModule) -> (id: String, label: String)? {
        guard case .approval(let request, let position) = module.displayedCard else { return nil }
        return (request.id, position.label)
    }

    @Test func positionLabelOnlyWithMany() {
        let single = module([("a", "s1")])
        #expect(shown(single)?.label == "")
        let two = module([("a", "s1"), ("b", "s2")])
        #expect(shown(two)?.id == "a")
        #expect(shown(two)?.label == "1/2")
    }

    @Test func stepsWithinBoundsWithoutWrapping() {
        let module = module([("a", "s1"), ("b", "s2")])
        module.showAdjacent(-1)
        #expect(shown(module)?.id == "a")
        module.showAdjacent(1)
        #expect(shown(module)?.id == "b")
        #expect(shown(module)?.label == "2/2")
        module.showAdjacent(1)
        #expect(shown(module)?.id == "b")
    }

    @Test func switchingRearmsAndOnlyTheShownRequestCanBeDecided() {
        let module = module([("a", "s1"), ("b", "s2")])
        clock.advance(by: 1)
        module.showAdjacent(1)
        module.decide(id: "b", .allow)
        module.decide(id: "a", .allow)
        #expect(module.approvals.count == 2)
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "a", .allow)
        #expect(module.approvals.count == 2)
        module.decide(id: "b", .allow)
        #expect(module.approvals.pending.map(\.id) == ["a"])
    }

    @Test func sessionClickShowsItsOldestRequestAndRearms() {
        let module = module([("a", "s1"), ("b", "s2"), ("c", "s2")])
        clock.advance(by: 1)
        module.selectSession(id: "s2")
        #expect(shown(module)?.id == "b")
        #expect(module.displayedCard.sessionID == "s2")
        module.decide(id: "b", .deny)
        #expect(module.approvals.count == 3)
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "b", .deny)
        #expect(module.approvals.pending.map(\.id) == ["a", "c"])
    }

    @Test func clickOnSessionWithoutPendingChangesNothing() {
        let module = module([("a", "s1"), ("b", "s2")])
        module.receive(.event(payload: Fixture.eventPayload(.stop, session: "idle")))
        module.showAdjacent(1)
        module.selectSession(id: "idle")
        #expect(shown(module)?.id == "b")
    }

    @Test func questionOnlySessionShowsItsQuestionAndBlocksDecisions() {
        let module = module([("a", "s1")])
        module.receive(.event(payload: Fixture.questionPayload(session: "s2")))
        #expect(shown(module)?.id == "a")
        clock.advance(by: 1)
        module.selectSession(id: "s2")
        guard case .question(let card, _) = module.displayedCard else {
            Issue.record("expected the question card, got \(module.displayedCard)")
            return
        }
        #expect(card.sessionID == "s2")
        module.decide(id: "a", .allow)
        #expect(module.approvals.count == 1)
        module.selectSession(id: "s1")
        #expect(shown(module)?.id == "a")
    }

    @Test func newApprovalTakesOverPickedQuestionAndRearms() {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.event(payload: Fixture.questionPayload(session: "s2")))
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload(session: "s1")))
        module.selectSession(id: "s2")
        guard case .question = module.displayedCard else {
            Issue.record("expected the picked question first")
            return
        }
        clock.advance(by: 1)
        module.receive(.permission(id: "b", payload: Fixture.permissionPayload(session: "s3")))
        #expect(shown(module)?.id == "a")
        module.decide(id: "a", .allow)
        #expect(module.approvals.count == 2)
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "a", .allow)
        #expect(module.approvals.pending.map(\.id) == ["b"])
    }

    @Test func pickedQuestionLeavingReturnsToApprovals() {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload(session: "s1")))
        module.receive(.event(payload: Fixture.questionPayload(session: "s2")))
        module.receive(.event(payload: Fixture.questionPayload(session: "s3")))
        module.selectSession(id: "s2")
        #expect(module.displayedCard.sessionID == "s2")
        clock.advance(by: 1)
        module.receive(.event(payload: Fixture.eventPayload(.stop, session: "s2")))
        #expect(shown(module)?.id == "a")
        module.decide(id: "a", .allow)
        #expect(module.approvals.count == 1)
    }

    @Test func pickingDuringDecidedViewRearmsAndOldTimerLeavesNewDecision() async throws {
        let module = module([("a", "s1"), ("b", "s2")])
        clock.advance(by: 1)
        module.decide(id: "a", .allow)
        try await Task.sleep(for: .seconds(1.2))
        module.selectSession(id: "s2")
        #expect(shown(module)?.id == "b")
        module.decide(id: "b", .deny)
        #expect(module.approvals.count == 1)
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "b", .deny)
        #expect(module.approvals.lastDecision?.request.id == "b")
        try await Task.sleep(for: .seconds(1.0))
        #expect(module.approvals.lastDecision?.request.id == "b")
        try await Task.sleep(for: .seconds(1.3))
        #expect(module.approvals.lastDecision == nil)
    }

    @Test func vanishedSelectionMovesToSameSessionAndRearms() {
        let module = module([("a", "s1"), ("b", "s2"), ("c", "s2")])
        module.selectSession(id: "s2")
        clock.advance(by: 1)
        module.receive(.cancelled(id: "b"))
        #expect(shown(module)?.id == "c")
        module.decide(id: "c", .allow)
        #expect(module.approvals.count == 2)
        clock.advance(by: ClaudeModule.armDelay)
        module.decide(id: "c", .allow)
        #expect(module.approvals.pending.map(\.id) == ["a"])
    }

    @Test func vanishedSelectionFallsBackToFront() {
        let module = module([("a", "s1"), ("b", "s2"), ("c", "s3")])
        module.selectSession(id: "s3")
        module.receive(.cancelled(id: "c"))
        #expect(shown(module)?.id == "a")
    }

    @Test func afterDecisionNextIsSameSessionThenFront() {
        let module = module([("a", "s1"), ("b", "s2"), ("c", "s1")])
        clock.advance(by: 1)
        module.decide(id: "a", .allow)
        guard case .decided = module.displayedCard else {
            Issue.record("expected the decided view")
            return
        }
        #expect(module.approvalCursor.pick(from: module.approvals.pending)?.id == "c")
        module.selectSession(id: "s1")
        clock.advance(by: 1)
        module.decide(id: "c", .allow)
        #expect(module.approvalCursor.pick(from: module.approvals.pending)?.id == "b")
    }

    @Test func nextRequestAfterDecisionDisplayIsRearmed() async {
        let module = module([("a", "s1"), ("b", "s1")])
        clock.advance(by: 1)
        module.decide(id: "a", .allow)
        clock.advance(by: ApprovalQueue.decisionDisplay)
        try? await Task.sleep(for: .seconds(ApprovalQueue.decisionDisplay + 0.2))
        #expect(shown(module)?.id == "b")
        module.decide(id: "b", .allow)
        #expect(module.approvals.count == 1)
    }

    @Test func questionsGetPositionsToo() {
        let module = ClaudeModule(settings: settings, clock: clock.read)
        module.receive(.event(payload: Fixture.questionPayload(session: "s1")))
        module.receive(.event(payload: Fixture.questionPayload(session: "s2")))
        guard case .question(let first, let position) = module.displayedCard else {
            Issue.record("expected a question card")
            return
        }
        #expect(first.sessionID == "s1")
        #expect(position.label == "1/2")
        module.showAdjacent(1)
        #expect(module.displayedCard.sessionID == "s2")
    }
}

@Suite struct SessionRowOrderTests {
    @Test func needsOfTheUserComeFirstThenRecency() {
        let base = Date(timeIntervalSinceReferenceDate: 0)
        func session(_ id: String, _ activity: SessionActivity, _ age: TimeInterval)
            -> ClaudeSession
        {
            ClaudeSession(
                id: id, projectName: id, activity: activity, lastSeen: base.addingTimeInterval(-age)
            )
        }
        let sessions = [
            session("idle-new", .waitingForInput, 1),
            session("running", .running, 2),
            session("answer", .running, 50),
            session("approve-old", .running, 90),
            session("approve-new", .running, 10),
        ]
        let approvals = [
            Fixture.request(id: "1", session: "approve-old"),
            Fixture.request(id: "2", session: "approve-old"),
            Fixture.request(id: "3", session: "approve-new"),
        ]
        let question = QuestionPayload.card(
            id: "q", payload: Fixture.questionPayload(session: "answer"), now: base)!
        let rows = SessionRowModel.rows(
            sessions: sessions, approvals: approvals, questions: [question])
        #expect(
            rows.map(\.id) == ["approve-new", "approve-old", "answer", "running", "idle-new"])
        #expect(rows[1].status.label == "승인 대기 2")
        #expect(rows[0].status.label == "승인 대기 1")
        #expect(rows[2].status.label == "답변 대기")
    }
}
