import SwiftUI
import TopNotyCore

struct SessionColumn: View {
    static let limitsRefresh: TimeInterval = 30

    let rows: [SessionRowModel]
    let selectedSessionID: String?
    let usage: UsageState
    let limits: (Date) -> LimitsBlock
    let accent: Color
    let select: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("세션")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NotchColor.text3)
                .frame(height: 16)
            VStack(alignment: .leading, spacing: 8) { rowViews }
                .frame(maxHeight: .infinity, alignment: .top)
            TimelineView(.periodic(from: .now, by: Self.limitsRefresh)) { context in
                LimitsBlockView(block: limits(context.date), accent: accent)
            }
        }
    }

    private var rowViews: some View {
        ForEach(rows) { row in
            let isSelected = row.id == selectedSessionID && row.status.hasPendingItem
            let percent = usage.contextPercent(sessionID: row.id)
            if row.status.hasPendingItem {
                Button {
                    select(row.id)
                } label: {
                    SessionRow(
                        row: row, percent: percent, isSelected: isSelected, accent: accent)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            } else {
                SessionRow(row: row, percent: percent, isSelected: false, accent: accent)
            }
        }
    }
}

struct SessionRow: View {
    let row: SessionRowModel
    let percent: Int?
    let isSelected: Bool
    let accent: Color

    private var session: ClaudeSession { row.session }
    private var status: SessionStatus { row.status }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if status.isActive {
                    Circle().fill(accent)
                } else {
                    Circle().strokeBorder(NotchColor.text3, lineWidth: 1.5)
                }
            }
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.projectName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(status.label)
                    .font(.system(size: 11))
                    .foregroundStyle(NotchColor.text2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ContextGauge(percent: percent, isOnSelectedRow: isSelected, accent: accent)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isSelected ? NotchColor.surface2 : NotchColor.surface1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct ContextGauge: View {
    let percent: Int?
    let isOnSelectedRow: Bool
    let accent: Color

    private var isHigh: Bool { (percent ?? 0) >= LimitsBlock.highPercent }

    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                Circle().stroke(
                    isOnSelectedRow ? NotchColor.border : NotchColor.surface2, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: CGFloat(percent ?? 0) / 100)
                    .stroke(
                        isHigh ? accent : NotchColor.text2,
                        style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 11, height: 11)
            .frame(width: 14, height: 14)
            Text(percent.map { "\($0)%" } ?? "—")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(isHigh ? accent : NotchColor.text2)
                .frame(width: 28, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent.map { "컨텍스트 \($0)% 사용" } ?? "컨텍스트 사용률 알 수 없음")
    }
}

struct LimitsBlockView: View {
    let block: LimitsBlock
    let accent: Color

    var body: some View {
        switch block {
        case .hidden:
            EmptyView()
        case .windows(let rows):
            container {
                VStack(spacing: 4) {
                    ForEach(rows) { LimitRowView(row: $0, accent: accent) }
                }
            }
        case .unlinked, .waiting, .noSubscription:
            container {
                Text(block.message ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(NotchColor.text3)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func container(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 12)
            .frame(height: 40)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(NotchColor.surface1))
    }
}

struct LimitRowView: View {
    let row: LimitRow
    let accent: Color

    private var isHigh: Bool { (row.percent ?? 0) >= LimitsBlock.highPercent }

    var body: some View {
        HStack(spacing: 6) {
            Text(row.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(NotchColor.text3)
                .frame(width: 26, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(NotchColor.surface2)
                    Capsule()
                        .fill(isHigh ? accent : NotchColor.text2)
                        .frame(width: proxy.size.width * CGFloat(row.percent ?? 0) / 100)
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
            Text(row.percent.map { "\($0)%" } ?? "—")
                .font(.system(size: 10, weight: .bold).monospacedDigit())
                .foregroundStyle(
                    isHigh ? accent : (row.percent == nil ? NotchColor.text3 : NotchColor.text1)
                )
                .frame(width: 28, alignment: .trailing)
            Text(row.resetText)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(NotchColor.text3)
                .frame(width: 34, alignment: .trailing)
        }
        .frame(height: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let percent = row.percent else { return "\(row.name) 한도 리셋됨" }
        return "\(row.name) 한도 \(percent)% 사용, \(row.resetText) 뒤 리셋"
    }
}
