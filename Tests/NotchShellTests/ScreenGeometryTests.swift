import CoreGraphics
import Testing
import TopNotyCore

@testable import NotchShell

@Suite struct ScreenGeometryTests {
    // Measured 2026-11-30 on the built-in 14" panel (NSScreen).
    private let builtIn = ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        safeAreaTop: 32,
        auxiliaryLeftWidth: 663,
        auxiliaryRightWidth: 664
    )
    private let external = ScreenMetrics(
        frame: CGRect(x: 1512, y: -98, width: 1920, height: 1080),
        safeAreaTop: 0,
        auxiliaryLeftWidth: nil,
        auxiliaryRightWidth: nil
    )

    @Test func builtInNotchIsMeasuredSize() {
        let geometry = ScreenGeometry.notchGeometry(for: builtIn)

        #expect(ScreenGeometry.hasHardwareNotch(builtIn))
        #expect(geometry.hasHardwareNotch)
        #expect(geometry.collapsedSize == CGSize(width: 185, height: 32))
        #expect(geometry.centerX == 663 + 92.5)
        #expect(geometry.screenTop == 982)
    }

    @Test func externalScreenGetsVirtualNotch() {
        let geometry = ScreenGeometry.notchGeometry(for: external)

        #expect(!ScreenGeometry.hasHardwareNotch(external))
        #expect(!geometry.hasHardwareNotch)
        #expect(geometry.collapsedSize == CGSize(width: 160, height: 24))
        #expect(geometry.centerX == 2472)
        #expect(geometry.screenTop == 982)
    }

    @Test func safeAreaWithoutAuxiliaryAreasFallsBackToVirtualNotch() {
        let odd = ScreenMetrics(
            frame: builtIn.frame,
            safeAreaTop: 32,
            auxiliaryLeftWidth: nil,
            auxiliaryRightWidth: 664
        )

        #expect(
            ScreenGeometry.notchGeometry(for: odd).collapsedSize == CGSize(width: 160, height: 24))
    }

    @Test func shapeSizesFollowSpec() {
        let notch = ScreenGeometry.notchGeometry(for: builtIn)
        let virtual = ScreenGeometry.notchGeometry(for: external)

        #expect(notch.size(for: .idle) == CGSize(width: 185, height: 32))
        #expect(notch.size(for: .live) == CGSize(width: 301, height: 32))
        #expect(notch.size(for: .expanded) == CGSize(width: 620, height: 220))
        #expect(virtual.size(for: .live) == CGSize(width: 276, height: 24))
        #expect(virtual.size(for: .expanded) == CGSize(width: 620, height: 212))
    }

    @Test func bottomRadiusDependsOnNotchKind() {
        let notch = ScreenGeometry.notchGeometry(for: builtIn)
        let virtual = ScreenGeometry.notchGeometry(for: external)

        #expect(notch.bottomRadius(for: .idle) == 10)
        #expect(notch.bottomRadius(for: .live) == 10)
        #expect(virtual.bottomRadius(for: .idle) == 8)
        #expect(notch.bottomRadius(for: .expanded) == 24)
        #expect(virtual.bottomRadius(for: .expanded) == 24)
    }

    @Test func panelFrameIsFixedExpandedSizePlusEarsAtTopCenter() {
        let notch = ScreenGeometry.notchGeometry(for: builtIn)
        let virtual = ScreenGeometry.notchGeometry(for: external)

        #expect(notch.panelFrame == CGRect(x: 437, y: 762, width: 637, height: 220))
        #expect(notch.panelFrame.midX == notch.centerX)
        #expect(virtual.panelFrame == CGRect(x: 2472 - 318, y: 982 - 212, width: 636, height: 212))
    }

    @Test func visibleRectHangsFromScreenTop() {
        let notch = ScreenGeometry.notchGeometry(for: builtIn)

        #expect(notch.visibleRect(for: .idle) == CGRect(x: 663, y: 950, width: 185, height: 32))
        #expect(notch.visibleRect(for: .live) == CGRect(x: 605, y: 950, width: 301, height: 32))
        #expect(notch.visibleRect(for: .expanded).minY == 762)
    }

    @Test func visibleRectIsInsidePanelFrame() {
        for metrics in [builtIn, external] {
            let geometry = ScreenGeometry.notchGeometry(for: metrics)
            for kind in [NotchShapeKind.idle, .live, .expanded] {
                #expect(geometry.panelFrame.contains(geometry.visibleRect(for: kind)))
            }
        }
    }

    @Test func containsIncludesTopEdgeAndExcludesMenuBarBeside() {
        let rect = ScreenGeometry.notchGeometry(for: builtIn).visibleRect(for: .idle)

        #expect(ScreenGeometry.contains(rect, CGPoint(x: 755, y: 982)))
        #expect(ScreenGeometry.contains(rect, CGPoint(x: 663, y: 950)))
        #expect(!ScreenGeometry.contains(rect, CGPoint(x: 640, y: 970)))
        #expect(!ScreenGeometry.contains(rect, CGPoint(x: 870, y: 970)))
        #expect(!ScreenGeometry.contains(rect, CGPoint(x: 755, y: 949)))
    }
}
