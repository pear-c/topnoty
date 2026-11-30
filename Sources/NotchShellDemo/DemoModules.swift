import Observation
import SwiftUI
import TopNotyCore

/// Stand-ins for the S2–S4 modules so the shell can be exercised on screen.
@MainActor
@Observable
final class DemoModule: NotchModule {
    let id: ModuleID
    let title: String
    var hasBadge = false
    var liveActivity: LiveActivity?
    @ObservationIgnored private let accent: Color

    init(_ id: ModuleID, title: String, accent: Color) {
        self.id = id
        self.title = title
        self.accent = accent
    }

    func makePanel() -> AnyView {
        AnyView(DemoPanel(title: title, accent: accent))
    }

    func start() async {}
    func stop() {}

    func setLive(_ isLive: Bool) {
        hasBadge = isLive && id == .claude
        liveActivity = isLive ? makeActivity() : nil
    }

    private func makeActivity() -> LiveActivity {
        switch id {
        case .player:
            LiveActivity(
                id: id,
                priority: LiveActivityPriority.nowPlaying,
                leading: DemoChip.view("music.note", accent),
                trailing: AnyView(DemoEqualizer(accent: accent))
            )
        case .claude:
            LiveActivity(
                id: id,
                priority: LiveActivityPriority.claudeApproval,
                leading: DemoChip.view("apple.terminal", accent),
                trailing: AnyView(DemoApprovalPill(accent: accent))
            )
        case .tray:
            LiveActivity(
                id: id,
                priority: LiveActivityPriority.trayDrag,
                leading: DemoChip.view("tray", accent),
                trailing: AnyView(
                    Text("놓기").font(.system(size: 11, weight: .bold)).foregroundStyle(accent)
                ),
                showsRing: true
            )
        case .system:
            LiveActivity(
                id: id,
                priority: LiveActivityPriority.systemAlert,
                leading: DemoChip.view("cpu", accent),
                trailing: AnyView(
                    Text("CPU 92%").font(.system(size: 11, weight: .bold)).foregroundStyle(accent))
            )
        }
    }
}

enum DemoChip {
    static func view(_ symbol: String, _ accent: Color) -> AnyView {
        AnyView(
            RoundedRectangle(cornerRadius: 6)
                .fill(NotchColor.surface1)
                .overlay(
                    Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(accent)
                )
        )
    }
}

struct DemoEqualizer: View {
    let accent: Color
    private let phases: [Double] = [-0.1, -0.45, -0.25, -0.6]

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(phases.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accent)
                        .frame(width: 3, height: 14 * scale(time + phases[index]))
                }
            }
            .frame(height: 14, alignment: .bottom)
        }
    }

    private func scale(_ time: Double) -> Double {
        let phase = time.truncatingRemainder(dividingBy: NotchTiming.equalizerPeriod)
        let wave = (1 - cos(2 * .pi * phase / NotchTiming.equalizerPeriod)) / 2
        return 0.35 + 0.65 * wave
    }
}

struct DemoApprovalPill: View {
    let accent: Color

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let phase = time.truncatingRemainder(dividingBy: NotchTiming.badgeBlinkPeriod)
            let wave = (1 + cos(2 * .pi * phase / NotchTiming.badgeBlinkPeriod)) / 2
            Text("승인 1")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(NotchColor.onAccent)
                .padding(.horizontal, 8)
                .frame(height: 18)
                .background(Capsule().fill(accent))
                .opacity(0.5 + 0.5 * wave)
        }
    }
}

struct DemoPanel: View {
    let title: String
    let accent: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(NotchColor.surface1)
            .overlay {
                VStack(spacing: 6) {
                    Text(title).font(.system(size: 18, weight: .bold))
                        .foregroundStyle(NotchColor.text1)
                    Text("가짜 모듈 패널 · 580 × 168")
                        .font(.system(size: 13))
                        .foregroundStyle(NotchColor.text2)
                }
            }
            .overlay(alignment: .topLeading) {
                Circle().fill(accent).frame(width: 8, height: 8).padding(12)
            }
    }
}
