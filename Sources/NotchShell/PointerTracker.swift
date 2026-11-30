import AppKit

struct PointerSample: Equatable {
    let location: CGPoint
    let isDragging: Bool
}

/// Global monitors see events bound for other apps, local monitors see our own.
/// An accessory app gets no SwiftUI hover while another app is frontmost, and a drag
/// produces `leftMouseDragged` instead of `mouseMoved`, so both kinds are watched.
@MainActor
final class PointerTracker {
    private static let watchedEvents: NSEvent.EventTypeMask = [
        .mouseMoved, .leftMouseDragged, .leftMouseUp,
    ]

    private var monitors: [Any] = []
    private let onSample: (PointerSample) -> Void

    init(onSample: @escaping (PointerSample) -> Void) {
        self.onSample = onSample
    }

    func start() {
        guard monitors.isEmpty else { return }
        let global = NSEvent.addGlobalMonitorForEvents(matching: Self.watchedEvents) {
            [weak self] event in
            let isDragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.report(isDragging: isDragging) }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: Self.watchedEvents) {
            [weak self] event in
            let isDragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.report(isDragging: isDragging) }
            return event
        }
        monitors = [global, local].compactMap { $0 }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    func report(isDragging: Bool) {
        onSample(PointerSample(location: NSEvent.mouseLocation, isDragging: isDragging))
    }
}
