import SwiftUI
import TopNotyCore

/// «한도 표시 (statusLine 연결)» under the hook row (mockup `Usage.dc.html`).
struct UsageLinkRow: View {
    @Bindable var usageLink: UsageLinkController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("한도 표시 (statusLine 연결)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
                if usageLink.status == .needsRelink {
                    SettingsButton(title: "다시 연결") { usageLink.link() }
                }
                Toggle("한도 표시", isOn: $usageLink.wantsLinked)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }
            .frame(height: 26)
            if usageLink.status == .linked, let command = usageLink.wrappedCommand {
                HStack(spacing: 8) {
                    Text("감싼 명령").fixedSize()
                    Text(command)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NotchColor.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SettingsStyle.background, in: .rect(cornerRadius: 6))
                }
                .font(.system(size: 11))
                .foregroundStyle(NotchColor.text3)
            }
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(NotchColor.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .overlay(alignment: .top) { SettingsDivider() }
        .alert(usageLink.notice ?? "", isPresented: $usageLink.isShowingNotice) {
            Button("확인", role: .cancel) {}
        }
    }

    private var statusText: String {
        switch usageLink.status {
        case .linked: "연결됨"
        case .notLinked: "연결 안 됨"
        case .needsRelink: "다시 연결 필요"
        case .unreadable(let reason): reason
        }
    }

    private var statusColor: AnyShapeStyle {
        switch usageLink.status {
        case .linked: AnyShapeStyle(NotchColor.text2)
        case .needsRelink: AnyShapeStyle(.tint)
        case .notLinked, .unreadable: AnyShapeStyle(NotchColor.text3)
        }
    }

    private var note: String {
        switch usageLink.status {
        case .linked:
            "\(Self.terminalOnly) Orca 같은 도구를 업데이트했다면 끄고 다시 켜야 새 statusLine 이 적용됩니다."
        case .needsRelink:
            "다른 도구나 사용자가 statusLine 을 바꿨습니다. 다시 연결하면 지금 명령을 감쌉니다."
        case .notLinked, .unreadable:
            "켜면 Claude Code 의 statusLine 에서 5시간 · 7일 한도를 받습니다 (Pro · Max 구독). "
                + "\(Self.terminalOnly) 기존 statusLine 은 그대로 함께 실행됩니다."
        }
    }

    /// Claude Code runs statusLine only in its terminal UI, so app and chat sessions send none.
    static let terminalOnly =
        "한도는 터미널에서 연 Claude Code 세션에서만 옵니다(앱 · 채팅 세션은 statusLine 을 실행하지 않음)."
}
