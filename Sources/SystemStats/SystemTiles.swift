import SwiftUI
import TopNotyCore

struct CPUTile: View {
    let snapshot: SystemSnapshot
    let isOver: Bool
    let accent: Color

    var body: some View {
        SystemTile(
            symbol: "cpu", label: "CPU",
            badge: isOver ? SystemText.badge(.cpu, pressure: snapshot.pressure) : nil,
            accent: accent
        ) {
            TileValue(
                value: SystemText.percent(snapshot.cpu?.total),
                detail: SystemText.cpuDetail(snapshot.cpu))
            HistoryBars(values: snapshot.cpuHistory.values, maximum: 100, color: accent)
        }
    }
}

struct MemoryTile: View {
    let snapshot: SystemSnapshot
    let isOver: Bool
    let accent: Color

    var body: some View {
        SystemTile(
            symbol: "memorychip", label: "메모리",
            badge: isOver ? SystemText.badge(.memory, pressure: snapshot.pressure) : nil,
            accent: accent
        ) {
            TileValue(
                value: SystemText.percent(snapshot.memory?.percent),
                detail: SystemText.memoryDetail(snapshot.memory, pressure: snapshot.pressure))
            HistoryBars(values: snapshot.memoryHistory.values, maximum: 100, color: accent)
        }
    }
}

struct BatteryTile: View {
    let battery: BatteryReading?
    let isOver: Bool
    let accent: Color

    var body: some View {
        SystemTile(
            symbol: SystemText.batterySymbol(battery?.percent), label: "배터리",
            badge: isOver ? SystemText.badge(.battery, pressure: .normal) : nil, accent: accent
        ) {
            if let battery {
                TileValue(
                    value: SystemText.percent(Double(battery.percent)),
                    detail: SystemText.batteryDetail(battery))
                Spacer(minLength: 0)
                BatteryGauge(percent: battery.percent, accent: accent)
                    .padding(.bottom, 2)
                Text(SystemText.batterySource(battery))
                    .font(.system(size: 11))
                    .foregroundStyle(NotchColor.text3)
            } else {
                Spacer(minLength: 0)
                Text("배터리 없음").font(.system(size: 13, weight: .semibold))
                Text("전원 어댑터 사용").font(.system(size: 11)).foregroundStyle(NotchColor.text2)
                Spacer(minLength: 0)
            }
        }
    }
}

struct BatteryGauge: View {
    let percent: Int
    let accent: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(NotchColor.surface2)
                Capsule().fill(accent)
                    .frame(width: proxy.size.width * CGFloat(min(100, max(0, percent))) / 100)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct NetworkTile: View {
    let snapshot: SystemSnapshot
    let accent: Color

    var body: some View {
        let maximum = max(
            SystemMetrics.networkFloor,
            (snapshot.downHistory.values + snapshot.upHistory.values).max() ?? 0)
        SystemTile(symbol: "arrow.up.arrow.down", label: "네트워크", badge: nil, accent: accent) {
            VStack(alignment: .leading, spacing: 2) {
                Text("↓ \(SystemText.rate(snapshot.network?.downBytesPerSecond))")
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                Text("↑ \(SystemText.rate(snapshot.network?.upBytesPerSecond))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(NotchColor.text2)
            }
            .lineLimit(1)
            .frame(height: 34)
            VStack(spacing: 2) {
                HistoryBars(values: snapshot.downHistory.values, maximum: maximum, color: accent)
                    .frame(maxHeight: SystemMetrics.networkHalfHeight)
                HistoryBars(
                    values: snapshot.upHistory.values, maximum: maximum,
                    color: NotchColor.text3, alignment: .top
                )
                .frame(maxHeight: SystemMetrics.networkHalfHeight)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

struct SystemAlertChip: View {
    let alert: SystemAlert
    let snapshot: SystemSnapshot
    let accent: Color

    var body: some View {
        SymbolChip(symbol: symbol, accent: accent, background: NotchColor.surface1)
    }

    private var symbol: String {
        switch alert {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .battery: SystemText.batterySymbol(snapshot.battery?.percent)
        }
    }
}

struct SystemAlertTrailing: View {
    let alert: SystemAlert
    let snapshot: SystemSnapshot
    let accent: Color

    var body: some View {
        HStack(spacing: 6) {
            if alert == .cpu {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(snapshot.cpuHistory.values.suffix(4).enumerated()), id: \.offset)
                    {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(accent)
                            .frame(width: 3, height: max(2, 14 * min(1, $0.element / 100)))
                    }
                }
                .frame(height: 14, alignment: .bottom)
                .accessibilityHidden(true)
            }
            Text(SystemText.liveText(alert, snapshot: snapshot))
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(accent)
        }
    }
}
