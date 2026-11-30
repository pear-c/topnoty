import Foundation
import Testing

@testable import NowPlaying

@Suite struct InterpolationTests {
    private func info(playing: Bool, rate: Double = 1, duration: TimeInterval? = 200)
        -> NowPlayingInfo
    {
        NowPlayingInfo(
            title: "t",
            duration: duration,
            elapsedTime: 72,
            timestamp: Fixture.epoch,
            playbackRate: rate,
            isPlaying: playing
        )
    }

    @Test func advancesWhilePlaying() {
        #expect(info(playing: true).elapsed(at: Fixture.epoch.addingTimeInterval(10)) == 82)
        #expect(
            info(playing: true, rate: 2).elapsed(at: Fixture.epoch.addingTimeInterval(10)) == 92)
    }

    @Test func holdsWhilePaused() {
        #expect(info(playing: false).elapsed(at: Fixture.epoch.addingTimeInterval(60)) == 72)
    }

    @Test func clampsToDurationAndZero() {
        #expect(info(playing: true).elapsed(at: Fixture.epoch.addingTimeInterval(500)) == 200)
        #expect(info(playing: true).elapsed(at: Fixture.epoch.addingTimeInterval(-500)) == 0)
    }

    @Test func progressNeedsDuration() {
        let now = Fixture.epoch.addingTimeInterval(28)
        #expect(info(playing: true).progress(at: now) == 0.5)
        #expect(info(playing: true, duration: nil).progress(at: now) == 0)
    }

    @Test func formatsTime() {
        #expect(TimeLabel.format(72) == "1:12")
        #expect(TimeLabel.format(225) == "3:45")
        #expect(TimeLabel.format(3725) == "1:02:05")
        #expect(TimeLabel.format(-3) == "0:00")
        #expect(TimeLabel.format(.nan) == "0:00")
    }
}
