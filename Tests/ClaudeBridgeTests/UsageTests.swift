import ClaudeProtocol
import Foundation
import Testing
import TopNotyCore

@testable import ClaudeBridge

@Suite struct UsageStateTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func status(
        session: String = "s1", tokens: Int = 15_500, size: Int? = 200_000,
        percent: String? = "8", fiveHour: (String, TimeInterval)? = ("23.5", 2 * 3600),
        sevenDay: (String, TimeInterval)? = ("41.2", 3 * 86400)
    ) -> JSONValue {
        var context: [JSONMember] = [JSONMember("total_input_tokens", .integer(tokens))]
        if let size { context.append(JSONMember("context_window_size", .integer(size))) }
        if let percent { context.append(JSONMember("used_percentage", .number(percent))) }
        var members = [
            JSONMember("session_id", .string(session)),
            JSONMember("context_window", .object(context)),
        ]
        let windows = [("five_hour", fiveHour), ("seven_day", sevenDay)].compactMap {
            name, window -> JSONMember? in
            guard let (used, after) = window else { return nil }
            let resets = Int(start.timeIntervalSince1970 + after)
            return JSONMember(
                name, .object(["used_percentage": .number(used), "resets_at": .integer(resets)]))
        }
        if !windows.isEmpty { members.append(JSONMember("rate_limits", .object(windows))) }
        return .object(members)
    }

    @Test func limitsAppearAndExpireWithTheClock() {
        var usage = UsageState()
        usage.applyStatus(Self.status())
        let now = Self.start
        #expect(
            LimitsBlock.make(isLinked: true, isBroken: false, usage: usage, now: now)
                == .windows([
                    LimitRow(name: "5시간", percent: 23, resetText: "2시간"),
                    LimitRow(name: "7일", percent: 41, resetText: "3일"),
                ]))
        let later = now.addingTimeInterval(2 * 3600 - 30 * 60)
        #expect(LimitsBlock.row(name: "5시간", usage.fiveHour, now: later).resetText == "30분")
        let expired = now.addingTimeInterval(2 * 3600)
        #expect(
            LimitsBlock.row(name: "5시간", usage.fiveHour, now: expired)
                == LimitRow(name: "5시간", percent: nil, resetText: "리셋됨"))
    }

    @Test func blockStates() {
        var usage = UsageState()
        let now = Self.start
        #expect(
            LimitsBlock.make(isLinked: false, isBroken: false, usage: usage, now: now) == .hidden)
        #expect(
            LimitsBlock.make(isLinked: true, isBroken: true, usage: usage, now: now) == .unlinked)
        #expect(
            LimitsBlock.make(isLinked: true, isBroken: false, usage: usage, now: now) == .waiting)

        usage.applyStatus(
            Self.status(tokens: 0, percent: nil, fiveHour: nil, sevenDay: nil))
        #expect(
            LimitsBlock.make(isLinked: true, isBroken: false, usage: usage, now: now) == .waiting)

        usage.applyStatus(Self.status(fiveHour: nil, sevenDay: nil))
        #expect(
            LimitsBlock.make(isLinked: true, isBroken: false, usage: usage, now: now)
                == .noSubscription)

        usage.applyStatus(Self.status())
        guard
            case .windows = LimitsBlock.make(
                isLinked: true, isBroken: false, usage: usage, now: now)
        else {
            Issue.record("limits must show once a payload carries them")
            return
        }
    }

    @Test func aFreshSessionWithoutLimitsKeepsTheKnownOnes() {
        var usage = UsageState()
        usage.applyStatus(Self.status(session: "a"))
        usage.applyStatus(
            Self.status(session: "b", tokens: 0, percent: nil, fiveHour: nil, sevenDay: nil))
        #expect(usage.fiveHour?.usedPercent == 23.5)
        #expect(!usage.hasResponseWithoutLimits)
    }

    @Test func contextFromStatusLineThenFromTranscriptUsesTheReportedWindow() {
        var usage = UsageState()
        usage.applyStatus(Self.status(tokens: 15_500, size: 200_000, percent: "8"))
        #expect(usage.contextPercent(sessionID: "s1") == 8)

        let usageFromTranscript = TranscriptUsage(model: "claude-opus-5-5", inputTokens: 100_000)
        usage.applyTranscript(sessionID: "s1", usage: usageFromTranscript)
        #expect(usage.contextPercent(sessionID: "s1") == 50)

        usage.applyTranscript(sessionID: "s2", usage: usageFromTranscript)
        #expect(usage.contextPercent(sessionID: "s2") == 10)

        usage.removeSession(id: "s1")
        #expect(usage.contextPercent(sessionID: "s1") == nil)
    }

    @Test func percentIsClampedAndRoundedDown() {
        #expect(UsageState.clampedPercent(41.9) == 41)
        #expect(UsageState.clampedPercent(-3) == 0)
        #expect(UsageState.clampedPercent(130) == 100)
    }
}

@Suite struct ContextWindowTests {
    @Test(arguments: [
        ("claude-opus-5-5", 1_000_000), ("claude-sonnet-5-5", 1_000_000),
        ("claude-haiku-5-5", 1_000_000), ("claude-fable-5-2", 1_000_000),
        ("claude-opus-4-8", 1_000_000), ("claude-opus-4-7", 1_000_000),
        ("us.anthropic.claude-opus-4-8-v1", 1_000_000), ("claude-sonnet-4-6[1m]", 1_000_000),
        ("claude-opus-4-6", 200_000), ("claude-sonnet-4-6", 200_000),
        ("claude-haiku-4-5", 200_000), ("some-gateway-model", 200_000),
    ])
    func defaultWindow(model: String, size: Int) {
        #expect(ContextWindow.size(model: model, usedTokens: 10_000) == size)
    }

    @Test func pastTwoHundredThousandMeansTheLargeWindow() {
        #expect(ContextWindow.size(model: "claude-opus-4-6", usedTokens: 200_001) == 1_000_000)
    }
}
