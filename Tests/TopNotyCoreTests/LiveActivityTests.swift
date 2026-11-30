import SwiftUI
import Testing

@testable import TopNotyCore

@MainActor
@Suite struct LiveActivityTests {
    private func activity(_ id: ModuleID, _ priority: Int) -> LiveActivity {
        LiveActivity(
            id: id,
            priority: priority,
            leading: AnyView(EmptyView()),
            trailing: AnyView(EmptyView())
        )
    }

    @Test func noActivitiesYieldsNil() {
        #expect(LiveActivity.highestPriority(in: []) == nil)
    }

    @Test func dragBeatsApprovalBeatsPlaying() {
        let all = [
            activity(.player, LiveActivityPriority.nowPlaying),
            activity(.claude, LiveActivityPriority.claudeApproval),
            activity(.tray, LiveActivityPriority.trayDrag),
        ]

        #expect(LiveActivity.highestPriority(in: all)?.id == .tray)
        #expect(LiveActivity.highestPriority(in: Array(all.dropLast()))?.id == .claude)
        #expect(LiveActivity.highestPriority(in: Array(all.dropLast(2)))?.id == .player)
    }

    @Test func systemAlertYieldsToEveryOtherActivity() {
        let system = activity(.system, LiveActivityPriority.systemAlert)

        #expect(LiveActivity.highestPriority(in: [system])?.id == .system)
        #expect(
            LiveActivity.highestPriority(in: [
                system, activity(.player, LiveActivityPriority.nowPlaying),
            ])?
            .id == .player)
    }
}
