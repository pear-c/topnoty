import AppKit
import Observation

public enum NowPlayingAvailability: Sendable, Equatable {
    case starting, ready, unavailable
}

@MainActor
@Observable
public final class NowPlayingState {
    public private(set) var info: NowPlayingInfo?
    public private(set) var availability = NowPlayingAvailability.starting
    public private(set) var artwork: NSImage?
    public private(set) var sourceName: String?
    public private(set) var now = Date()

    @ObservationIgnored private var artworkSource: Data?
    @ObservationIgnored private var nameSource: String?

    public init() {}

    public var elapsed: TimeInterval { info?.elapsed(at: now) ?? 0 }
    public var progress: Double { info?.progress(at: now) ?? 0 }
    public var isPlaying: Bool { info?.isPlaying ?? false }

    public func apply(_ output: AdapterOutput, at date: Date = Date()) {
        availability = .ready
        now = date
        switch output {
        case .cleared:
            info = nil
            artwork = nil
            artworkSource = nil
            sourceName = nil
            nameSource = nil
        case .info(let incoming):
            refreshArtwork(incoming.artworkData)
            refreshSourceName(incoming.sourceBundleIdentifier)
            info = incoming
        }
    }

    public func markRestarting() {
        apply(.cleared)
        availability = .starting
    }

    public func markUnavailable() {
        apply(.cleared)
        availability = .unavailable
    }

    public func tick(at date: Date) {
        now = date
    }

    private func refreshArtwork(_ data: Data?) {
        guard data != artworkSource else { return }
        artworkSource = data
        artwork = data.flatMap { NSImage(data: $0) }
    }

    private func refreshSourceName(_ bundleID: String) {
        guard bundleID != nameSource else { return }
        nameSource = bundleID
        sourceName = AppNameResolver.displayName(forBundleID: bundleID)
    }
}

enum AppNameResolver {
    @MainActor
    static func displayName(forBundleID bundleID: String) -> String? {
        guard
            !bundleID.isEmpty,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return nil }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }
}
