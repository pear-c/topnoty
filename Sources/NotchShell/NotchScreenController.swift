import AppKit
import SwiftUI
import TopNotyCore

/// One screen: its fixed-frame panel, the SwiftUI root, and click-through switching.
@MainActor
final class NotchScreenController {
    let descriptor: ScreenDescriptor
    let model: NotchScreenModel
    let panel: NotchPanel
    private var lastSample: PointerSample?
    private var isClosed = false

    init(
        descriptor: ScreenDescriptor,
        modules: [any NotchModule],
        settings: TopNotySettings,
        openSettings: @escaping @MainActor () -> Void,
        scheduler: NotchScheduler = .live,
        onPointerActivity: @escaping (Bool) -> Void
    ) {
        let geometry = ScreenGeometry.notchGeometry(for: descriptor.metrics)
        self.descriptor = descriptor
        self.model = NotchScreenModel(
            geometry: geometry,
            modules: modules,
            settings: settings,
            openSettings: openSettings,
            scheduler: scheduler
        )
        self.panel = NotchPanel(frame: geometry.panelFrame)

        let hosting = NotchHostingView(rootView: NotchRootView(model: model))
        hosting.onPointerActivity = onPointerActivity
        panel.contentView = hosting
        panel.orderFrontRegardless()
        observeShape()
    }

    var panelFrame: CGRect { panel.frame }

    func handle(_ sample: PointerSample) {
        lastSample = sample
        model.isDragging = sample.isDragging
        let rect = model.geometry.visibleRect(for: model.shapeKind)
        let isInside = ScreenGeometry.contains(rect, sample.location)
        if panel.ignoresMouseEvents == isInside {
            panel.ignoresMouseEvents = !isInside
        }
        if isInside != model.state.isPointerInside {
            model.send(isInside ? .pointerEntered : .pointerExited)
        }
    }

    func send(_ event: NotchEvent) {
        model.send(event)
    }

    /// A stationary pointer sends no events, so re-run the hit test whenever the shape changes.
    private func observeShape() {
        withObservationTracking {
            _ = model.shapeKind
        } onChange: { [weak self] in
            // onChange runs in willSet on the mutating thread; every mutation is on the main actor.
            MainActor.assumeIsolated {
                guard let self else { return }
                _ = self.model.scheduler.schedule(.zero) { [weak self] in
                    self?.shapeDidChange()
                }
            }
        }
    }

    private func shapeDidChange() {
        guard !isClosed else { return }
        observeShape()
        if let lastSample { handle(lastSample) }
    }

    func bringToFront() {
        panel.orderFrontRegardless()
    }

    func close() {
        isClosed = true
        model.cancelTimers()
        panel.orderOut(nil)
        panel.close()
    }
}

/// Reports pointer movement while the pointer is over our own (non-ignoring) panel,
/// where the global monitor is silent, and lets the first click land without activation.
final class NotchHostingView: NSHostingView<NotchRootView> {
    var onPointerActivity: ((Bool) -> Void)?
    private var trackingArea: NSTrackingArea?

    required init(rootView: NotchRootView) {
        super.init(rootView: rootView)
        sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointerActivity?(false)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointerActivity?(false)
    }

    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        onPointerActivity?(true)
    }
}
