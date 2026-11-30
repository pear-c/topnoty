import SwiftUI
import TopNotyCore

struct NotchTopBar: View {
    let model: NotchScreenModel

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: NotchMetrics.controlSpacing) {
                ForEach(model.modules.map(\.id), id: \.self) { id in
                    if let module = model.module(id) {
                        tabButton(module)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: NotchMetrics.controlSpacing) {
                pinButton
                settingsButton
            }
        }
        .padding(.horizontal, NotchMetrics.topBarInset)
    }

    private func tabButton(_ module: any NotchModule) -> some View {
        let isSelected = model.state.selectedTab == module.id
        return Button {
            model.send(.tabSelected(module.id))
        } label: {
            HStack(spacing: 6) {
                Text(module.title)
                    .font(.system(size: 12, weight: .semibold))
                if module.hasBadge {
                    Circle()
                        .fill(model.accent)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: NotchMetrics.controlHeight)
            .foregroundStyle(isSelected ? NotchColor.text1 : NotchColor.text2)
            .background(Capsule().fill(isSelected ? NotchColor.surface2 : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var pinButton: some View {
        let isPinned = model.state.isPinned
        return iconButton(
            symbol: "pin",
            label: "펼친 상태로 고정",
            isHighlighted: isPinned
        ) {
            model.send(.pinToggled)
        }
        .accessibilityAddTraits(isPinned ? .isSelected : [])
    }

    private var settingsButton: some View {
        iconButton(symbol: "slider.horizontal.3", label: "설정 열기", isHighlighted: false) {
            model.openSettings()
        }
    }

    private func iconButton(
        symbol: String,
        label: String,
        isHighlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: NotchMetrics.controlHeight)
                .foregroundStyle(isHighlighted ? NotchColor.text1 : NotchColor.text2)
                .background(Capsule().fill(isHighlighted ? NotchColor.surface2 : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
