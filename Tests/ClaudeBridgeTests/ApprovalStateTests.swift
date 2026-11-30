import ClaudeProtocol
import Foundation
import Testing

@testable import ClaudeBridge

@Suite struct ApprovalQueueTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func keepsArrivalOrderAndShowsDecisionForTwoSeconds() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "a"))
        queue.enqueue(Fixture.request(id: "b"))
        #expect(queue.current?.id == "a")
        #expect(queue.decide(id: "a", .allow, at: start)?.id == "a")
        #expect(queue.current?.id == "b")
        #expect(queue.lastDecision?.decision == .allow)
        #expect(queue.isShowingDecision(at: start.addingTimeInterval(1.9)))
        #expect(!queue.isShowingDecision(at: start.addingTimeInterval(2)))
        queue.clearDecision()
        #expect(queue.lastDecision == nil)
        #expect(queue.count == 1)
    }

    @Test func decidingUnknownRequestDoesNothing() {
        var queue = ApprovalQueue()
        #expect(queue.decide(id: "missing", .allow, at: start) == nil)
        #expect(queue.lastDecision == nil)
    }

    @Test func postToolUsePrefersSameInput() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "a", command: "ls"))
        queue.enqueue(Fixture.request(id: "b", command: "rm x"))
        let event = Fixture.event(
            .postToolUse, tool: "Bash", input: .object(["command": .string("rm x")]))
        #expect(queue.resolveAfterToolUse(event)?.id == "b")
        #expect(queue.pending.map(\.id) == ["a"])
    }

    @Test func postToolUseFallsBackToOldestOfSameToolInSession() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "other-session", session: "s2"))
        queue.enqueue(Fixture.request(id: "edit", tool: "Edit"))
        queue.enqueue(Fixture.request(id: "a", command: "one"))
        queue.enqueue(Fixture.request(id: "b", command: "two"))
        let event = Fixture.event(
            .postToolUse, tool: "Bash", input: .object(["command": .string("x")]))
        #expect(queue.resolveAfterToolUse(event)?.id == "a")
        #expect(queue.pending.map(\.id) == ["other-session", "edit", "b"])
    }

    @Test func postToolUseOfNotchAllowedRequestRemovesNothingElse() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "a", command: "one"))
        queue.enqueue(Fixture.request(id: "b", command: "two"))
        _ = queue.decide(id: "a", .allow, at: start)
        let event = Fixture.event(
            .postToolUse, tool: "Bash", input: .object(["command": .string("one")]))
        #expect(queue.resolveAfterToolUse(event) == nil)
        #expect(queue.pending.map(\.id) == ["b"])
    }

    @Test func allowedMemoryMatchesExactlyAndFallbackOnlyHitsPending() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "a", command: "one"))
        queue.enqueue(Fixture.request(id: "b", command: "two"))
        _ = queue.decide(id: "a", .allow, at: start)
        let unrelated = Fixture.event(
            .postToolUse, tool: "Bash", input: .object(["command": .string("three")]))
        #expect(queue.resolveAfterToolUse(unrelated)?.id == "b")
        queue.enqueue(Fixture.request(id: "c", command: "four"))
        let allowedRan = Fixture.event(
            .postToolUse, tool: "Bash", input: .object(["command": .string("one")]))
        #expect(queue.resolveAfterToolUse(allowedRan) == nil)
        #expect(queue.pending.map(\.id) == ["c"])
    }

    @Test func postToolUseFromOtherToolOrSessionIsIgnored() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "a"))
        #expect(queue.resolveAfterToolUse(Fixture.event(.postToolUse, tool: "Read")) == nil)
        #expect(
            queue.resolveAfterToolUse(Fixture.event(.postToolUse, session: "s2", tool: "Bash"))
                == nil)
        #expect(queue.count == 1)
    }

    @Test func turnEndRemovesOnlyThatSession() {
        var queue = ApprovalQueue()
        queue.enqueue(Fixture.request(id: "a"))
        queue.enqueue(Fixture.request(id: "b", session: "s2"))
        queue.enqueue(Fixture.request(id: "c"))
        #expect(queue.removeAll(sessionID: "s1").map(\.id) == ["a", "c"])
        #expect(queue.pending.map(\.id) == ["b"])
    }
}

@Suite struct SessionListTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func tracksActivityFromEvents() {
        var list = SessionList()
        list.apply(Fixture.event(.sessionStart), at: start)
        #expect(list.sessions.first?.activity == .waitingForInput)
        list.apply(Fixture.event(.userPromptSubmit), at: start)
        #expect(list.sessions.first?.activity == .running)
        list.apply(Fixture.event(.stop), at: start)
        #expect(list.sessions.first?.activity == .waitingForInput)
        #expect(list.sessions.first?.projectName == "topnoty")
        list.apply(Fixture.event(.sessionEnd), at: start)
        #expect(list.sessions.isEmpty)
    }

    @Test func mostRecentFirst() {
        var list = SessionList()
        list.apply(Fixture.event(.userPromptSubmit, session: "a"), at: start)
        list.apply(Fixture.event(.userPromptSubmit, session: "b"), at: start.addingTimeInterval(1))
        list.apply(Fixture.event(.stop, session: "a"), at: start.addingTimeInterval(2))
        #expect(list.sessions.map(\.id) == ["a", "b"])
    }

    @Test func prunesAfterTwelveSilentHours() {
        var list = SessionList()
        list.apply(Fixture.event(.stop, session: "old"), at: start)
        list.apply(Fixture.event(.stop, session: "new"), at: start.addingTimeInterval(3600))
        list.pruneStale(at: start.addingTimeInterval(12 * 3600 - 1))
        #expect(list.sessions.count == 2)
        list.pruneStale(at: start.addingTimeInterval(12 * 3600))
        #expect(list.sessions.map(\.id) == ["new"])
    }
}

@Suite struct HookPayloadTests {
    @Test func summarizesBashCommandAndFilePath() {
        #expect(
            HookPayload.summary(of: .object(["command": .string("swift build")])) == "swift build")
        #expect(
            HookPayload.summary(
                of: .object(["file_path": .string("/a/b.swift"), "content": .string("x")]))
                == "/a/b.swift")
        #expect(HookPayload.summary(of: .object(["other": .integer(1)])) == "")
    }

    @Test func keepsLaterLinesVisible() {
        let summary = HookPayload.summary(
            of: .object(["command": .string("echo hi\n  rm -rf build\n")]))
        #expect(summary == "echo hi ↵ rm -rf build")
    }

    @Test func truncatesLongSummary() {
        let long = String(repeating: "a", count: 1000)
        let summary = HookPayload.summary(of: .object(["command": .string(long)]))
        #expect(summary.count == HookPayload.summaryLimit + 1)
        #expect(summary.hasSuffix("…"))
    }

    @Test func projectNameIsLastPathComponent() {
        #expect(HookPayload.projectName(cwd: "/Users/me/Developer/topnoty") == "topnoty")
        #expect(HookPayload.projectName(cwd: "/Users/me/dotfiles/") == "dotfiles")
        #expect(HookPayload.projectName(cwd: nil) == "?")
    }

    @Test func requestNeedsSessionAndTool() {
        let missingTool = Fixture.eventPayload(.permissionRequest)
        #expect(HookPayload.approvalRequest(id: "a", payload: missingTool, now: Date()) == nil)
        let request = Fixture.request(id: "a")
        #expect(request.toolName == "Bash")
        #expect(request.summary == "ls")
    }

    @Test func statusLabelsFollowMockup() {
        let running = ClaudeSession(id: "a", projectName: "p", activity: .running, lastSeen: Date())
        let idle = ClaudeSession(
            id: "a", projectName: "p", activity: .waitingForInput, lastSeen: Date())
        #expect(SessionStatus(session: running, hasPendingRequest: true).label == "승인 대기")
        #expect(SessionStatus(session: running, hasPendingRequest: false).label == "실행 중")
        #expect(SessionStatus(session: idle, hasPendingRequest: false).label == "입력 대기")
        #expect(!SessionStatus(session: idle, hasPendingRequest: false).isActive)
    }

    @Test func relativeAgeLabels() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(RelativeAge.label(since: start, now: start.addingTimeInterval(59)) == "방금")
        #expect(RelativeAge.label(since: start, now: start.addingTimeInterval(125)) == "2분 전")
        #expect(RelativeAge.label(since: start, now: start.addingTimeInterval(7300)) == "2시간 전")
    }

    @Test func blinkCurveSpansMockupRange() {
        let values = stride(from: 0.0, to: 1.6, by: 0.05).map {
            BlinkCurve.opacity(at: Date(timeIntervalSinceReferenceDate: $0))
        }
        #expect(abs(values.max()! - 1) < 0.01)
        #expect(abs(values.min()! - 0.5) < 0.01)
    }
}
