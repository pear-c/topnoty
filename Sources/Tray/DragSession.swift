import AppKit

/// drag pasteboard 의 changeCount 가 기준선에서 바뀌고 파일 URL 이 있을 때만 «파일 drag» 로 본다.
struct DragSession: Equatable {
    private(set) var baseline: Int
    private(set) var isFileDrag = false

    init(baseline: Int) { self.baseline = baseline }

    mutating func dragged(changeCount: Int, hasFileURLs: Bool) {
        guard !isFileDrag else { return }
        isFileDrag = changeCount != baseline && hasFileURLs
    }

    mutating func released(changeCount: Int) {
        isFileDrag = false
        baseline = changeCount
    }
}

@MainActor
final class DragMonitor {
    private let pasteboard: NSPasteboard
    private let onChange: @MainActor (Bool) -> Void
    private var session: DragSession
    private var monitors: [Any] = []

    init(
        pasteboard: NSPasteboard = NSPasteboard(name: .drag),
        onChange: @escaping @MainActor (Bool) -> Void
    ) {
        self.pasteboard = pasteboard
        self.onChange = onChange
        session = DragSession(baseline: pasteboard.changeCount)
    }

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                let type = event.type
                MainActor.assumeIsolated { self?.handle(type) }
            }
        ) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: { [weak self] event in
                let type = event.type
                MainActor.assumeIsolated { self?.handle(type) }
                return event
            }
        ) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if session.isFileDrag { onChange(false) }
        session.released(changeCount: pasteboard.changeCount)
    }

    private func handle(_ type: NSEvent.EventType) {
        let before = session.isFileDrag
        switch type {
        case .leftMouseDragged:
            session.dragged(
                changeCount: pasteboard.changeCount,
                hasFileURLs: pasteboard.canReadObject(
                    forClasses: [NSURL.self],
                    options: [.urlReadingFileURLsOnly: true]
                )
            )
        case .leftMouseUp:
            session.released(changeCount: pasteboard.changeCount)
        default:
            return
        }
        if session.isFileDrag != before { onChange(session.isFileDrag) }
    }
}
