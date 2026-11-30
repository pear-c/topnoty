import SwiftUI
import TopNotyCore

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NotchColor.text2)
                .frame(height: 16)
            VStack(spacing: 0) { content }
                .background(SettingsStyle.card, in: .rect(cornerRadius: SettingsStyle.cardRadius))
        }
    }
}

struct SettingsRow<Content: View>: View {
    var showsDivider = true
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) { content }
            .padding(.horizontal, 14)
            .frame(height: SettingsStyle.rowHeight)
            .overlay(alignment: .top) {
                if showsDivider { SettingsDivider() }
            }
    }
}

struct SettingsDivider: View {
    var body: some View {
        SettingsStyle.divider.frame(height: 1)
    }
}

struct SecondaryText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(NotchColor.text2)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

struct SettingsButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(SettingsStyle.button, in: .rect(cornerRadius: 8))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

extension View {
    func settingsPicker() -> some View {
        pickerStyle(.menu)
            .labelsHidden()
            .font(.system(size: 12))
            .fixedSize()
    }
}
