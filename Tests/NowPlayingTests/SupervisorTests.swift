import Foundation
import Testing
import os

@testable import NowPlaying

@Suite struct SupervisorTests {
    @Test func policyDelays() {
        let policy = RetryPolicy.standard
        #expect(policy.delay(afterFailures: 1) == .seconds(2))
        #expect(policy.delay(afterFailures: 2) == .seconds(8))
        #expect(policy.delay(afterFailures: 3) == .seconds(30))
        #expect(policy.delay(afterFailures: 4) == nil)
        #expect(policy.delay(afterFailures: 0) == nil)
    }

    @Test func givesUpAfterThreeRetries() async {
        let launches = OSAllocatedUnfairLock(initialState: 0)
        let supervisor = AdapterSupervisor(
            sleep: { _ in },
            launch: { _ in
                launches.withLock { $0 += 1 }
                return 1
            }
        )
        var events: [AdapterEvent] = []
        for await event in supervisor.events() { events.append(event) }
        #expect(
            events == [
                .restarting(attempt: 1, delay: .seconds(2)),
                .restarting(attempt: 2, delay: .seconds(8)),
                .restarting(attempt: 3, delay: .seconds(30)),
                .gaveUp,
            ])
        #expect(launches.withLock { $0 } == 4)
    }

    @Test func receivingDataResetsFailureCount() async {
        let launches = OSAllocatedUnfairLock(initialState: 0)
        let supervisor = AdapterSupervisor(
            sleep: { _ in },
            launch: { onLine in
                let count = launches.withLock { value -> Int in
                    value += 1
                    return value
                }
                if count == 3 { onLine(Fixture.playingMicros) }
                return 1
            }
        )
        var events: [AdapterEvent] = []
        for await event in supervisor.events() { events.append(event) }
        let delays = events.compactMap { event -> Duration? in
            if case .restarting(_, let delay) = event { return delay }
            return nil
        }
        #expect(delays == [.seconds(2), .seconds(8), .seconds(2), .seconds(8), .seconds(30)])
        #expect(events.last == .gaveUp)
        #expect(events.contains { if case .output = $0 { true } else { false } })
    }

    @Test func skipsGarbageLines() async {
        let supervisor = AdapterSupervisor(
            policy: RetryPolicy(delays: []),
            sleep: { _ in },
            launch: { onLine in
                onLine("warning: something")
                onLine(Fixture.empty)
                return 1
            }
        )
        var events: [AdapterEvent] = []
        for await event in supervisor.events() { events.append(event) }
        #expect(events == [.output(.cleared), .gaveUp])
    }

    @Test func cleanExitDoesNotRestart() async {
        let launches = OSAllocatedUnfairLock(initialState: 0)
        let supervisor = AdapterSupervisor(
            sleep: { _ in Issue.record("sleep must not be called") },
            launch: { _ in
                launches.withLock { $0 += 1 }
                return 0
            }
        )
        var events: [AdapterEvent] = []
        for await event in supervisor.events() { events.append(event) }
        #expect(events == [.gaveUp])
        #expect(launches.withLock { $0 } == 1)
    }
}
