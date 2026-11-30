import AppKit
import Testing
import TopNotyCore

@testable import NotchShell

@MainActor
@Suite struct NotchScreenControllerTests {
    private let descriptor = ScreenDescriptor(
        displayID: 1,
        isBuiltIn: true,
        metrics: ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            auxiliaryLeftWidth: 663,
            auxiliaryRightWidth: 664
        )
    )

    private func makeController(
        _ modules: [StubModule],
        trigger: ExpandTrigger = .click
    ) throws -> NotchScreenController {
        NotchScreenController(
            descriptor: descriptor,
            modules: modules,
            settings: try makeTestSettings(trigger: trigger),
            openSettings: {},
            onPointerActivity: { _ in }
        )
    }

    private func pointer(_ x: CGFloat, _ y: CGFloat, dragging: Bool = false) -> PointerSample {
        PointerSample(location: CGPoint(x: x, y: y), isDragging: dragging)
    }

    @Test func panelIsConfiguredAboveMenuBarOnAllSpaces() throws {
        let controller = try makeController(StubModule.trio())
        defer { controller.close() }
        let panel = controller.panel

        #expect(panel.level.rawValue == NSWindow.Level.mainMenu.rawValue + 3)
        #expect(panel.styleMask.contains(.borderless))
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(
            panel.collectionBehavior
                == [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        )
        #expect(panel.frame == CGRect(x: 437, y: 762, width: 637, height: 220))
        #expect(!panel.canBecomeKey)
    }

    @Test func constrainFrameRectKeepsFrameInsideMenuBar() throws {
        let controller = try makeController(StubModule.trio())
        defer { controller.close() }
        let frame = CGRect(x: 437, y: 762, width: 637, height: 220)

        #expect(controller.panel.constrainFrameRect(frame, to: nil) == frame)
    }

    @Test func idlePanelPassesClicksBesideTheNotch() throws {
        let controller = try makeController(StubModule.trio())
        defer { controller.close() }

        controller.handle(pointer(600, 970))
        #expect(controller.panel.ignoresMouseEvents)

        controller.handle(pointer(890, 975))
        #expect(controller.panel.ignoresMouseEvents)

        controller.handle(pointer(755, 975))
        #expect(!controller.panel.ignoresMouseEvents)
        #expect(controller.model.state.isPointerInside)

        controller.handle(pointer(600, 970))
        #expect(controller.panel.ignoresMouseEvents)
        #expect(!controller.model.state.isPointerInside)
    }

    @Test func liveActivityWidensTheClickableArea() throws {
        let modules = StubModule.trio()
        modules[0].goLive(priority: LiveActivityPriority.nowPlaying)
        let controller = try makeController(modules)
        defer { controller.close() }

        controller.handle(pointer(620, 970))
        #expect(!controller.panel.ignoresMouseEvents)

        controller.handle(pointer(600, 970))
        #expect(controller.panel.ignoresMouseEvents)
    }

    @Test func expandedAreaCapturesPointerBelowMenuBar() throws {
        let controller = try makeController(StubModule.trio())
        defer { controller.close() }

        controller.send(.clicked)
        controller.handle(pointer(755, 800))

        #expect(!controller.panel.ignoresMouseEvents)
        #expect(controller.model.state.isExpanded)
    }

    @Test func dragIntoNotchExpandsInClickMode() async throws {
        let controller = try makeController(StubModule.trio(), trigger: .click)
        defer { controller.close() }

        controller.handle(pointer(755, 975, dragging: true))
        try await Task.sleep(for: .milliseconds(250))

        #expect(controller.model.state.isExpanded)
    }
}
