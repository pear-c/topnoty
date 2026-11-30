import SwiftUI
import TopNotyCore

enum SystemMetrics {
    static let tileSize = CGSize(width: 139, height: 168)
    static let tileSpacing: CGFloat = 8
    static let tilePadding: CGFloat = 12
    static let tileRadius: CGFloat = 14
    static let ringWidth: CGFloat = 1.5
    static let barWidth: CGFloat = 3
    static let barSpacing: CGFloat = 1
    static let networkHalfHeight: CGFloat = 24
    static let networkFloor = 64.0 * 1024
}

struct SystemPanel: View {
    let module: SystemModule

    var body: some View {
        let snapshot = module.snapshot
        let alerts = module.activeAlerts
        let accent = module.settings.accent.color
        HStack(spacing: SystemMetrics.tileSpacing) {
            CPUTile(snapshot: snapshot, isOver: alerts.contains(.cpu), accent: accent)
            MemoryTile(snapshot: snapshot, isOver: alerts.contains(.memory), accent: accent)
            BatteryTile(
                battery: snapshot.battery, isOver: alerts.contains(.battery), accent: accent)
            NetworkTile(snapshot: snapshot, accent: accent)
        }
        .frame(width: NotchMetrics.panelSize.width, height: NotchMetrics.panelSize.height)
        .background(NotchColor.background)
        .foregroundStyle(NotchColor.text1)
        .onAppear { module.panelVisibilityChanged(true) }
        .onDisappear { module.panelVisibilityChanged(false) }
    }
}

struct SystemTile<Content: View>: View {
    let symbol: String
    let label: String
    let badge: String?
    let accent: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SymbolChip(symbol: symbol, accent: accent, background: NotchColor.surface2)
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColor.text3)
                Spacer(minLength: 0)
                if let badge { AlertBadge(text: badge, accent: accent) }
            }
            .frame(height: 20)
            content
        }
        .padding(SystemMetrics.tilePadding)
        .frame(
            width: SystemMetrics.tileSize.width, height: SystemMetrics.tileSize.height,
            alignment: .topLeading
        )
        .background(NotchColor.surface1, in: .rect(cornerRadius: SystemMetrics.tileRadius))
        .overlay {
            if badge != nil {
                RoundedRectangle(cornerRadius: SystemMetrics.tileRadius)
                    .strokeBorder(accent, lineWidth: SystemMetrics.ringWidth)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SymbolChip: View {
    let symbol: String
    let accent: Color
    let background: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(accent)
            .frame(width: 20, height: 20)
            .background(background, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)
    }
}

struct AlertBadge: View {
    let text: String
    let accent: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(NotchColor.onAccent)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(accent, in: Capsule())
    }
}

struct TileValue: View {
    let value: String
    let detail: String

    var body: some View {
        Text(value)
            .font(.system(size: 24, weight: .bold).monospacedDigit())
            .frame(height: 28)
        Text(detail)
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(NotchColor.text2)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Recent samples as thin rounded bars, newest on the right and brightest.
struct HistoryBars: View {
    let values: [Double]
    let maximum: Double
    let color: Color
    var alignment = VerticalAlignment.bottom

    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: alignment, spacing: SystemMetrics.barSpacing) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: SystemMetrics.barWidth / 2)
                        .fill(color)
                        .opacity(index == values.count - 1 ? 1 : 0.35 + 0.4 * Double(index) / 28)
                        .frame(
                            width: SystemMetrics.barWidth,
                            height: max(2, proxy.size.height * min(1, value / maximum)))
                }
            }
            .frame(
                width: proxy.size.width, height: proxy.size.height,
                alignment: Alignment(horizontal: .trailing, vertical: alignment))
        }
        .accessibilityHidden(true)
    }
}
