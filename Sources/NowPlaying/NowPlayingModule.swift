import Observation
import SwiftUI
import TopNotyCore

@MainActor
@Observable
public final class NowPlayingModule: NotchModule {
    public static let pausedHold = Duration.seconds(10)

    public let id = ModuleID.player
    public let title = "재생"
    public let state = NowPlayingState()

    public var hasBadge: Bool { false }
    public private(set) var showsActivity = false

    @ObservationIgnored let settings: TopNotySettings
    @ObservationIgnored private let events: @Sendable () -> AsyncStream<AdapterEvent>
    @ObservationIgnored private let sendCommand: @Sendable (Int) async -> Void
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var consumeTask: Task<Void, Never>?
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var isPanelVisible = false

    public convenience init(paths: AdapterPaths, settings: TopNotySettings) {
        let supervisor = AdapterProcess.supervisor(paths: paths)
        self.init(
            settings: settings,
            events: { supervisor.events() },
            sendCommand: { id in
                _ = await AdapterProcess.execute(
                    paths: paths,
                    command: PlaybackControl.arguments(for: id)
                )
            },
            sleep: { try await Task.sleep(for: $0) }
        )
    }

    init(
        settings: TopNotySettings,
        events: @escaping @Sendable () -> AsyncStream<AdapterEvent>,
        sendCommand: @escaping @Sendable (Int) async -> Void,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.settings = settings
        self.events = events
        self.sendCommand = sendCommand
        self.sleep = sleep
    }

    public var liveActivity: LiveActivity? {
        guard showsActivity else { return nil }
        let isPlaying = state.isPlaying
        let accent = settings.accent.color
        return LiveActivity(
            id: .player,
            priority: LiveActivityPriority.nowPlaying,
            leading: AnyView(NoteChip(accent: accent)),
            trailing: AnyView(EqualizerBars(isPlaying: isPlaying, accent: accent))
        )
    }

    public func makePanel() -> AnyView {
        AnyView(NowPlayingPanel(module: self))
    }

    public func start() async {
        guard consumeTask == nil else { return }
        let stream = events()
        consumeTask = Task { [weak self] in
            for await event in stream {
                guard let self else { return }
                self.handle(event)
            }
        }
    }

    public func stop() {
        consumeTask?.cancel()
        consumeTask = nil
        holdTask?.cancel()
        holdTask = nil
        tickTask?.cancel()
        tickTask = nil
        showsActivity = false
    }

    public func perform(_ action: PlaybackAction) {
        guard let info = state.info,
            let commandID = PlaybackControl.commandID(for: action, info: info)
        else { return }
        let send = sendCommand
        Task { await send(commandID) }
    }

    public func canPerform(_ action: PlaybackAction) -> Bool {
        guard let info = state.info else { return false }
        return PlaybackControl.commandID(for: action, info: info) != nil
    }

    public func panelVisibilityChanged(_ isVisible: Bool) {
        isPanelVisible = isVisible
        updateTicker()
    }

    func handle(_ event: AdapterEvent) {
        switch event {
        case .output(let output):
            state.apply(output)
            updateActivity()
        case .restarting:
            state.markRestarting()
            updateActivity()
        case .gaveUp:
            state.markUnavailable()
            updateActivity()
        }
        updateTicker()
    }

    private func updateActivity() {
        guard let info = state.info else {
            holdTask?.cancel()
            holdTask = nil
            showsActivity = false
            return
        }
        if info.isPlaying {
            holdTask?.cancel()
            holdTask = nil
            showsActivity = true
        } else if showsActivity && holdTask == nil {
            startPausedHold()
        }
    }

    private func startPausedHold() {
        let sleep = sleep
        holdTask = Task { [weak self] in
            do { try await sleep(Self.pausedHold) } catch { return }
            guard !Task.isCancelled else { return }
            self?.endPausedHold()
        }
    }

    private func endPausedHold() {
        holdTask = nil
        showsActivity = false
    }

    private func updateTicker() {
        let shouldTick = isPanelVisible && state.isPlaying
        if !shouldTick {
            tickTask?.cancel()
            tickTask = nil
            if isPanelVisible { state.tick(at: Date()) }
            return
        }
        guard tickTask == nil else { return }
        state.tick(at: Date())
        let sleep = sleep
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await sleep(.seconds(1)) } catch { return }
                guard let self else { return }
                self.state.tick(at: Date())
            }
        }
    }
}
