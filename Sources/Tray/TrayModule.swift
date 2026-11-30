import AppKit
import Observation
import SwiftUI
import TopNotyCore
import os

@MainActor
@Observable
public final class TrayModule: NotchModule {
    /// AirDrop 아이콘: 제한 없는 SF Symbol (U6).
    static let airDropSymbol = "dot.radiowaves.up.forward"

    private nonisolated static let logger = Logger(subsystem: "TopNoty", category: "Tray")

    public let id = ModuleID.tray
    public let title = "트레이"
    public let store: TrayStore
    public private(set) var isFileDragging = false
    var isDropTargeted = false

    @ObservationIgnored private let accent: @MainActor () -> Color
    @ObservationIgnored private var dragMonitor: DragMonitor?

    public var hasBadge: Bool { false }

    public var liveActivity: LiveActivity? {
        guard isFileDragging else { return nil }
        let accent = accent()
        return LiveActivity(
            id: id,
            priority: LiveActivityPriority.trayDrag,
            leading: AnyView(TrayChip(accent: accent)),
            trailing: AnyView(
                Text("놓기").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
            ),
            showsRing: true
        )
    }

    public init(
        store: TrayStore = TrayStore(),
        accent: @escaping @MainActor () -> Color = { AccentChoice.lime.color }
    ) {
        self.store = store
        self.accent = accent
    }

    public func makePanel() -> AnyView {
        AnyView(TrayPanel(module: self))
    }

    public func start() async {
        store.reload()
        guard dragMonitor == nil else { return }
        let monitor = DragMonitor { [weak self] dragging in self?.applyFileDrag(dragging) }
        monitor.start()
        dragMonitor = monitor
    }

    public func stop() {
        dragMonitor?.stop()
        dragMonitor = nil
        isFileDragging = false
    }

    func applyFileDrag(_ dragging: Bool) { isFileDragging = dragging }

    var accentColor: Color { accent() }

    func sendViaAirDrop() {
        let urls = store.urls
        guard !urls.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop),
            service.canPerform(withItems: urls)
        else {
            Self.logger.error("AirDrop unavailable for \(urls.count) items")
            return
        }
        service.perform(withItems: urls)
    }

    func dragProvider(for id: TrayItem.ID) -> NSItemProvider {
        guard let url = store.url(for: id), let provider = NSItemProvider(contentsOf: url) else {
            Self.logger.error(
                "drag provider unavailable for item \(id.uuidString, privacy: .public)")
            return NSItemProvider()
        }
        return provider
    }
}
