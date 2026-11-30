import Foundation

public struct MediaCommand: Sendable, Equatable {
    public let id: Int
    public let name: String?
    public let isEnabled: Bool

    public init(id: Int, name: String? = nil, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
    }
}

public struct NowPlayingInfo: Sendable, Equatable {
    public var title: String
    public var artist: String?
    public var album: String?
    public var artworkData: Data?
    public var duration: TimeInterval?
    public var elapsedTime: TimeInterval
    public var timestamp: Date?
    public var playbackRate: Double
    public var isPlaying: Bool
    public var bundleIdentifier: String
    public var parentBundleIdentifier: String?
    public var supportedCommands: [MediaCommand]?

    public init(
        title: String,
        artist: String? = nil,
        album: String? = nil,
        artworkData: Data? = nil,
        duration: TimeInterval? = nil,
        elapsedTime: TimeInterval = 0,
        timestamp: Date? = nil,
        playbackRate: Double = 1,
        isPlaying: Bool = true,
        bundleIdentifier: String = "",
        parentBundleIdentifier: String? = nil,
        supportedCommands: [MediaCommand]? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkData = artworkData
        self.duration = duration
        self.elapsedTime = elapsedTime
        self.timestamp = timestamp
        self.playbackRate = playbackRate
        self.isPlaying = isPlaying
        self.bundleIdentifier = bundleIdentifier
        self.parentBundleIdentifier = parentBundleIdentifier
        self.supportedCommands = supportedCommands
    }

    public var sourceBundleIdentifier: String { parentBundleIdentifier ?? bundleIdentifier }

    /// `elapsedTime + (now − timestamp) × playbackRate`, 0…duration 로 제한한다.
    public func elapsed(at now: Date) -> TimeInterval {
        var value = elapsedTime
        if isPlaying, let timestamp {
            value += now.timeIntervalSince(timestamp) * playbackRate
        }
        value = max(0, value)
        if let duration, duration > 0 { value = min(value, duration) }
        return value
    }

    public func progress(at now: Date) -> Double {
        guard let duration, duration > 0 else { return 0 }
        return elapsed(at: now) / duration
    }
}

public enum TimeLabel {
    public static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }
}
