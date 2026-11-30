import ClaudeProtocol
import Foundation
import Testing
import TopNotyCore

@testable import ClaudeBridge

@Suite struct QuestionPayloadTests {
    let now = Date(timeIntervalSinceReferenceDate: 0)

    @Test func parsesCapturedShape() throws {
        let card = try #require(
            QuestionPayload.card(id: "q", payload: Fixture.questionPayload(), now: now))
        #expect(card.projectName == "topnoty")
        #expect(card.question == "Which fruit should we pack?")
        #expect(card.header == "Fruit")
        #expect(card.additionalQuestionCount == 1)
        #expect(card.optionLabels == ["Apple", "Banana", "Cherry", "Durian"])
    }

    @Test func capsLengths() throws {
        let long = String(repeating: "q", count: 1000)
        let input = JSONValue.object([
            "questions": .array([
                .object([
                    "question": .string(long),
                    "options": .array([.object(["label": .string(long)])]),
                ])
            ])
        ])
        let card = try #require(
            QuestionPayload.card(id: "q", payload: Fixture.questionPayload(input: input), now: now))
        #expect(card.question?.count == QuestionPayload.questionLimit + 1)
        #expect(card.optionLabels.first?.count == QuestionPayload.labelLimit + 1)
    }

    @Test(arguments: [
        JSONValue.null,
        .object([:]),
        .object(["questions": .array([])]),
        .object(["questions": .string("nope")]),
        .object(["questions": .array([.object(["question": .integer(3)])])]),
        .object(["questions": .array([.object(["question": .string("  \n ")])])]),
    ])
    func unknownShapeFallsBackToToolName(_ input: JSONValue) throws {
        let card = try #require(
            QuestionPayload.card(id: "q", payload: Fixture.questionPayload(input: input), now: now))
        #expect(card.question == nil)
        #expect(card.header == nil)
        #expect(card.optionLabels.isEmpty)
        #expect(card.additionalQuestionCount == 0)
        #expect(card.toolName == "AskUserQuestion")
    }

    @Test func recognizesOnlyQuestionPermission() {
        #expect(QuestionPayload.isQuestion(Fixture.questionPayload()))
        #expect(!QuestionPayload.isQuestion(Fixture.permissionPayload()))
        #expect(!QuestionPayload.isQuestion(Fixture.answeredQuestionPayload()))
    }
}

@Suite struct QuestionQueueTests {
    let now = Date(timeIntervalSinceReferenceDate: 0)

    func card(_ id: String, session: String = "s1", input: JSONValue? = nil) -> QuestionCard {
        let payload =
            input.map { Fixture.questionPayload(session: session, input: $0) }
            ?? Fixture.questionPayload(session: session)
        return QuestionPayload.card(id: id, payload: payload, now: now)!
    }

    func event(_ payload: JSONValue) -> HookEvent {
        HookPayload.event(payload: payload)!
    }

    @Test func answeredQuestionIsMatchedDespiteAddedAnswers() {
        var queue = QuestionQueue()
        queue.enqueue(card("other", input: .object(["questions": .array([])])))
        queue.enqueue(card("asked"))
        queue.resolveAfterToolUse(event(Fixture.answeredQuestionPayload()))
        #expect(queue.cards.map(\.id) == ["other"])
    }

    @Test func fallsBackToOldestInSession() {
        var queue = QuestionQueue()
        queue.enqueue(card("elsewhere", session: "s2"))
        queue.enqueue(card("a", input: .object(["questions": .array([])])))
        queue.enqueue(card("b", input: .object([:])))
        queue.resolveAfterToolUse(event(Fixture.answeredQuestionPayload()))
        #expect(queue.cards.map(\.id) == ["elsewhere", "b"])
    }

    @Test func ignoresOtherToolsAndSessions() {
        var queue = QuestionQueue()
        queue.enqueue(card("a"))
        queue.resolveAfterToolUse(event(Fixture.eventPayload(.postToolUse, tool: "Bash")))
        queue.resolveAfterToolUse(event(Fixture.answeredQuestionPayload(session: "s2")))
        #expect(queue.count == 1)
    }

    @Test func dismissAndTurnEnd() {
        var queue = QuestionQueue()
        queue.enqueue(card("a"))
        queue.enqueue(card("b", session: "s2"))
        queue.enqueue(card("c"))
        queue.dismiss(id: "a")
        #expect(queue.current?.id == "b")
        queue.removeAll(sessionID: "s1")
        #expect(queue.cards.map(\.id) == ["b"])
    }
}

@MainActor
@Suite struct ClaudeModuleQuestionTests {
    let settings = TopNotySettings(
        defaults: UserDefaults(suiteName: "topnoty-question-tests-\(UUID().uuidString)")!)

    @Test func questionEventShowsCardAndQuestionCount() throws {
        let module = ClaudeModule(settings: settings)
        module.receive(.event(payload: Fixture.questionPayload()))
        #expect(module.questions.current?.question == "Which fruit should we pack?")
        #expect(module.approvals.count == 0)
        #expect(module.waitingCount == .questions(1))
        #expect(module.waitingCount?.text == "질문 1")
        #expect(module.liveActivity?.priority == LiveActivityPriority.claudeApproval)
        #expect(module.hasBadge)
        let session = try #require(module.sessionList.sessions.first)
        let status = SessionStatus(
            session: session, hasPendingRequest: false, hasPendingQuestion: true)
        #expect(status.label == "답변 대기")
    }

    @Test func approvalOutranksQuestion() {
        let module = ClaudeModule(settings: settings)
        module.receive(.event(payload: Fixture.questionPayload()))
        module.receive(.permission(id: "a", payload: Fixture.permissionPayload(session: "s2")))
        #expect(module.waitingCount == .approvals(1))
        #expect(module.waitingCount?.text == "승인 1")
        #expect(module.approvals.current?.id == "a")
        #expect(module.questions.count == 1)
    }

    @Test func olderHookPermissionBecomesCardNotApproval() {
        let module = ClaudeModule(settings: settings)
        module.receive(.permission(id: "old", payload: Fixture.questionPayload()))
        #expect(module.approvals.count == 0)
        #expect(module.questions.count == 1)
    }

    @Test func answeredQuestionLeaves() {
        let module = ClaudeModule(settings: settings)
        module.receive(.event(payload: Fixture.questionPayload()))
        module.receive(.event(payload: Fixture.answeredQuestionPayload()))
        #expect(module.questions.count == 0)
        #expect(module.waitingCount == nil)
        #expect(!module.hasBadge)
    }

    @Test(arguments: [HookEventName.userPromptSubmit, .stop, .sessionEnd])
    func turnEndClearsSessionQuestions(_ name: HookEventName) {
        let module = ClaudeModule(settings: settings)
        module.receive(.event(payload: Fixture.questionPayload()))
        module.receive(.event(payload: Fixture.questionPayload(session: "s2")))
        module.receive(.event(payload: Fixture.eventPayload(name)))
        #expect(module.questions.cards.map(\.sessionID) == ["s2"])
    }

    @Test func dismissIsScreenOnly() throws {
        let module = ClaudeModule(settings: settings)
        module.receive(.event(payload: Fixture.questionPayload()))
        let id = try #require(module.questions.current?.id)
        module.dismissQuestion(id: id)
        #expect(module.questions.count == 0)
        #expect(module.approvals.lastDecision == nil)
    }
}
