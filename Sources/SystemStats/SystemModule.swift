import Foundation
import Observation
import SwiftUI
import TopNotyCore

extension AlertThresholds {
    public init(battery: BatteryAlertSetting, cpu: CPUAlertSetting, memory: MemoryAlertSetting) {
        let pressure: MemoryPressure? =
            switch memory {
            case .off: nil
            case .warning: .warning
            case .critical: .critical
            }
        self.init(
            batteryBelow: battery == .off ? nil : battery.rawValue,
            cpuAtLeast: cpu == .off ? nil : cpu.rawValue,
            memoryAtLeast: pressure
        )
    }
}

@MainActor
@Observable
public final class SystemModule: NotchModule {
    public let id = ModuleID.system
    public let title = "시스템"
    public var hasBadge: Bool { false }

    public private(set) var snapshot = SystemSnapshot()
    public private(set) var activeAlerts: Set<SystemAlert> = []
    public private(set) var banner: SystemAlert?

    @ObservationIgnored let settings: TopNotySettings
    @ObservationIgnored private let sampler: any SystemSampling
    @ObservationIgnored private let clock: @Sendable () -> TimeInterval
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var engine = SystemStatsEngine()
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private(set) var isPanelVisible = false

    public convenience init(settings: TopNotySettings) {
        self.init(
            settings: settings,
            sampler: LiveSystemSampler(),
            clock: { ProcessInfo.processInfo.systemUptime },
            sleep: { try await Task.sleep(for: $0) }
        )
    }

    init(
        settings: TopNotySettings,
        sampler: any SystemSampling,
        clock: @escaping @Sendable () -> TimeInterval,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) {
        self.settings = settings
        self.sampler = sampler
        self.clock = clock
        self.sleep = sleep
    }

    var isRunning: Bool { loopTask != nil }

    public var liveActivity: LiveActivity? {
        guard let banner else { return nil }
        let accent = settings.accent.color
        return LiveActivity(
            id: .system,
            priority: LiveActivityPriority.systemAlert,
            leading: AnyView(SystemAlertChip(alert: banner, snapshot: snapshot, accent: accent)),
            trailing: AnyView(
                SystemAlertTrailing(alert: banner, snapshot: snapshot, accent: accent))
        )
    }

    public func makePanel() -> AnyView {
        AnyView(SystemPanel(module: self))
    }

    public func start() async {
        guard loopTask == nil else { return }
        runLoop()
    }

    public func stop() {
        loopTask?.cancel()
        loopTask = nil
        banner = nil
        engine.resetCounters()
        snapshot = engine.snapshot
    }

    public func panelVisibilityChanged(_ isVisible: Bool) {
        guard isVisible != isPanelVisible else { return }
        isPanelVisible = isVisible
        guard loopTask != nil else { return }
        loopTask?.cancel()
        runLoop()
    }

    var thresholds: AlertThresholds {
        AlertThresholds(
            battery: settings.batteryAlert, cpu: settings.cpuAlert, memory: settings.memoryAlert)
    }

    /// Takes one sample and returns how long to wait before the next one.
    func tick() -> TimeInterval {
        let now = clock()
        engine.ingest(sampler.sample(), at: now, thresholds: thresholds)
        snapshot = engine.snapshot
        activeAlerts = engine.alerts.active
        banner = engine.alerts.banner(at: now)
        return SamplingPolicy.delay(
            panelVisible: isPanelVisible,
            now: now,
            nextBannerChange: engine.alerts.nextBannerChange(after: now)
        )
    }

    private func runLoop() {
        let sleep = sleep
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = self?.tick() else { return }
                do { try await sleep(.milliseconds(Int((delay * 1000).rounded(.up)))) } catch {
                    return
                }
            }
        }
    }
}
