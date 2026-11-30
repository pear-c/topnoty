import SwiftUI
import TopNotyCore

struct SystemAlertSection: View {
    @Bindable var settings: TopNotySettings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("시스템 알림")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColor.text2)
                Spacer()
                Button("기본값(보통)으로") { settings.resetSystemAlerts() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(settings.accent.color)
            }
            .frame(height: 16)
            VStack(spacing: 0) { rows }
                .background(SettingsStyle.card, in: .rect(cornerRadius: SettingsStyle.cardRadius))
            Text("네트워크는 알림 없이 패널에만 보입니다")
                .font(.system(size: 11))
                .foregroundStyle(NotchColor.text3)
        }
    }

    @ViewBuilder
    private var rows: some View {
        AlertRow(label: "배터리 낮음", hint: "미만 · 충전 중 제외", showsDivider: false) {
            SegmentedChoice(
                label: "배터리 낮음", selection: $settings.batteryAlert,
                options: BatteryAlertSetting.allCases.map { ($0, Self.label($0.rawValue)) })
        }
        AlertRow(label: "CPU 높음", hint: "이상 30초 지속") {
            SegmentedChoice(
                label: "CPU 높음", selection: $settings.cpuAlert,
                options: CPUAlertSetting.allCases.map { ($0, Self.label($0.rawValue)) })
        }
        AlertRow(label: "메모리 압박", hint: "이상") {
            SegmentedChoice(
                label: "메모리 압박", selection: $settings.memoryAlert,
                options: [(.off, "끄기"), (.warning, "경고"), (.critical, "위험")])
        }
    }

    private static func label(_ percent: Int) -> String {
        percent == 0 ? "끄기" : "\(percent)%"
    }
}

private struct AlertRow<Control: View>: View {
    let label: String
    let hint: String
    var showsDivider = true
    @ViewBuilder let control: Control

    var body: some View {
        SettingsRow(showsDivider: showsDivider) {
            Text(label)
                .frame(maxWidth: .infinity, alignment: .leading)
            SecondaryText(hint)
            control
        }
    }
}

/// Equal-width segments drawn to the mockup; the AppKit segmented control ignores the width
/// and paints the selection in the system accent.
struct SegmentedChoice<Value: Hashable>: View {
    static var width: CGFloat { 196 }

    let label: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? NotchColor.text1 : NotchColor.text2)
                        .frame(maxWidth: .infinity, minHeight: 20, maxHeight: 20)
                        .background(
                            isSelected ? NotchColor.border : .clear, in: .rect(cornerRadius: 6)
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(label) \(option.title)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(width: Self.width, height: 26)
        .background(SettingsStyle.background, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(NotchColor.border, lineWidth: 1))
    }
}
