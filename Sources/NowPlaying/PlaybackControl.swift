import Foundation

public enum PlaybackAction: Sendable, Equatable {
    case togglePlayPause, next, previous
}

public enum MediaCommandID {
    public static let play = 0
    public static let pause = 1
    public static let togglePlayPause = 2
    public static let next = 4
    public static let previous = 5
}

public enum PlaybackControl {
    /// payload 의 `supportedCommands` 에서 켜진 명령만 고른다. 목록이 없으면 검증을 adapter 에 맡긴다.
    public static func commandID(for action: PlaybackAction, info: NowPlayingInfo) -> Int? {
        let candidates: [Int]
        switch action {
        case .togglePlayPause:
            candidates = [
                info.isPlaying ? MediaCommandID.pause : MediaCommandID.play,
                MediaCommandID.togglePlayPause,
            ]
        case .next: candidates = [MediaCommandID.next]
        case .previous: candidates = [MediaCommandID.previous]
        }
        guard let supported = info.supportedCommands else { return candidates.first }
        return candidates.first { id in supported.contains { $0.id == id && $0.isEnabled } }
    }

    public static func arguments(for commandID: Int) -> [String] {
        ["send", String(commandID)]
    }
}
