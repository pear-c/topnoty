import Foundation
import Testing

@testable import NowPlaying

@Suite struct AdapterLineTests {
    @Test func parsesMicrosPayload() throws {
        let output = try #require(try AdapterLine.parse(Fixture.playingMicros))
        guard case .info(let info) = output else {
            Issue.record("expected info")
            return
        }
        #expect(info.title == "새벽 드라이브")
        #expect(info.artist == "예시 아티스트")
        #expect(info.album == "예시 앨범")
        #expect(info.isPlaying)
        #expect(info.duration == 225)
        #expect(info.elapsedTime == 72)
        #expect(info.timestamp == Fixture.epoch)
        #expect(info.bundleIdentifier == "com.apple.Music")
        #expect(info.supportedCommands?.count == 5)
        #expect(
            info.supportedCommands?.last
                == MediaCommand(id: 5, name: "PreviousTrack", isEnabled: false))
    }

    @Test func parsesSecondsAndIsoTimestamp() throws {
        let output = try #require(try AdapterLine.parse(Fixture.pausedSeconds))
        guard case .info(let info) = output else {
            Issue.record("expected info")
            return
        }
        #expect(!info.isPlaying)
        #expect(info.duration == 200.5)
        #expect(info.elapsedTime == 30.25)
        #expect(info.timestamp == Date(timeIntervalSince1970: 1_764_496_800))
        #expect(info.playbackRate == 1)
        #expect(info.sourceBundleIdentifier == "com.parent")
        #expect(info.supportedCommands == nil)
    }

    @Test func emptyOrTitlelessPayloadClears() throws {
        #expect(try AdapterLine.parse(Fixture.empty) == .cleared)
        #expect(try AdapterLine.parse(Fixture.missingTitle) == .cleared)
    }

    @Test func ignoresNonDataType() throws {
        #expect(try AdapterLine.parse(Fixture.otherType) == nil)
    }

    @Test func rejectsGarbage() {
        #expect(throws: AdapterLineError.notJSONObject) { try AdapterLine.parse(Fixture.garbage) }
    }

    @Test func decodesArtwork() throws {
        let line =
            #"{"type":"data","diff":false,"payload":{"title":"t","playing":true,"artworkData":"AQID"}}"#
        guard case .info(let info) = try #require(try AdapterLine.parse(line)) else {
            Issue.record("expected info")
            return
        }
        #expect(info.artworkData == Data([1, 2, 3]))
    }

    @Test func parsesRecordedStreamLine() throws {
        guard case .info(let info) = try #require(try AdapterLine.parse(Fixture.recordedStream))
        else {
            Issue.record("expected info")
            return
        }
        #expect(info.title == "예시 곡")
        #expect(info.artist == "예시 아티스트")
        #expect(info.album == "예시 앨범")
        #expect(info.isPlaying)
        #expect(info.playbackRate == 1)
        #expect(info.duration == 225)
        #expect(info.elapsedTime == 72)
        #expect(info.timestamp == Fixture.epoch)
        #expect(info.artworkData == Data([1, 2, 3, 4]))
        #expect(info.bundleIdentifier == "com.example.Player")
        #expect(info.supportedCommands?.map(\.id) == [0, 1, 2, 3, 4, 5, 24])
        #expect(PlaybackControl.commandID(for: .togglePlayPause, info: info) == 1)
        #expect(PlaybackControl.commandID(for: .next, info: info) == 4)
        #expect(PlaybackControl.commandID(for: .previous, info: info) == 5)
    }
}
