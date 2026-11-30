import Foundation

@testable import NowPlaying

enum Fixture {
    static let supportedCommands =
        #"[{"id":0,"name":"Play","enabled":true},{"id":1,"name":"Pause","enabled":true},"#
        + #"{"id":2,"name":"TogglePlayPause","enabled":true},{"id":4,"name":"NextTrack","enabled":true},"#
        + #"{"id":5,"name":"PreviousTrack","enabled":false}]"#

    static let playingMicros =
        #"{"type":"data","diff":false,"payload":{"title":"새벽 드라이브","artist":"예시 아티스트","#
        + #""album":"예시 앨범","bundleIdentifier":"com.apple.Music","playing":true,"playbackRate":1,"#
        + #""durationMicros":225000000,"elapsedTimeMicros":72000000,"#
        + #""timestampEpochMicros":1764500000000000,"supportedCommands":\#(supportedCommands)}}"#

    static let pausedSeconds =
        #"{"type":"data","diff":false,"payload":{"title":"Song","bundleIdentifier":"com.spotify.client","#
        + #""parentApplicationBundleIdentifier":"com.parent","playing":false,"playbackRate":0,"#
        + #""duration":200.5,"elapsedTime":30.25,"timestamp":"2025-11-30T10:00:00Z"}}"#

    /// 2026-11-30 stream --no-diff --micros 실측 줄. 곡 정보·아트워크·식별자는 가짜 값으로 바꿨다.
    static let recordedStream =
        #"""
        {"type":"data","diff":false,"payload":{"playbackRate":1,"timestampEpochMicros":1764500000000000,"album":"예시 앨범","elapsedTimeMicros":72000000,"playing":true,"supportedCommands":[{"id":0,"name":"Play","enabled":true},{"id":1,"name":"Pause","enabled":true},{"id":2,"name":"TogglePlayPause","enabled":true},{"id":3,"name":"Stop","enabled":true},{"id":4,"name":"NextTrack","enabled":true},{"id":5,"name":"PreviousTrack","enabled":true},{"id":24,"enabled":true,"options":{"kMRMediaRemoteCommandInfoCanBeControlledByScrubbingKey":false,"kMRMediaRemoteCommandInfoSupportsReferencePosition":false},"name":"SeekToPlaybackPosition"}],"bundleIdentifier":"com.example.Player","processIdentifier":12345,"artworkData":"AQIDBA==","title":"예시 곡","artworkMimeType":"image/jpeg","artist":"예시 아티스트","durationMicros":225000000,"contentItemIdentifier":"fixture-item"}}
        """#

    static let empty = #"{"type":"data","diff":false,"payload":{}}"#
    static let missingTitle =
        #"{"type":"data","diff":false,"payload":{"playing":true,"bundleIdentifier":"x"}}"#
    static let otherType = #"{"type":"log","payload":{}}"#
    static let garbage = "not json"

    static let epoch = Date(timeIntervalSince1970: 1_764_500_000)
}
