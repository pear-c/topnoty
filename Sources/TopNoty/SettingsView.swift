import AppKit
import ClaudeBridge
import SwiftUI
import TopNotyCore

enum SettingsStyle {
    static let windowSize = CGSize(width: 560, height: 660)
    static let background = Color(hex: 0x1E1E20)
    static let card = Color(hex: 0x2A2A2D)
    static let divider = Color(hex: 0x3A3A3D)
    static let button = Color(hex: 0x3A3A3D)
    static let rowHeight: CGFloat = 40
    static let headerHeight: CGFloat = 40
    static let cardRadius: CGFloat = 10
}

struct SettingsView: View {
    @Bindable var settings: TopNotySettings
    let hook: HookController
    let loginItem: LoginItemController
    let environment: AppEnvironment
    let claudeModule: () -> ClaudeModule?

    var body: some View {
        VStack(spacing: 0) {
            Text("TopNoty 설정")
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: SettingsStyle.headerHeight)
                .overlay(alignment: .bottom) { SettingsDivider() }
            VStack(spacing: 14) {
                SettingsSection(title: "일반") { generalRows }
                SettingsSection(title: "모듈") { moduleRows }
                if settings.enabledModules.contains(.system) {
                    SystemAlertSection(settings: settings)
                }
                versionRow
            }
            .padding(.top, 14)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .foregroundStyle(NotchColor.text1)
        .tint(settings.accent.color)
        .frame(width: SettingsStyle.windowSize.width, height: SettingsStyle.windowSize.height)
        .background(SettingsStyle.background)
        .ignoresSafeArea()
        .alert(
            hook.notice ?? "",
            isPresented: Binding(
                get: { hook.notice != nil },
                set: { if !$0 { hook.notice = nil } }
            )
        ) {
            Button("확인", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var generalRows: some View {
        SettingsRow(showsDivider: false) {
            Text("로그인 시 실행")
            Spacer()
            if let note = loginItem.note {
                SecondaryText(note)
            }
            Toggle(
                "로그인 시 실행",
                isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled)
            )
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!loginItem.isAvailable)
        }
        SettingsRow {
            Text("펼치는 방법")
            Spacer()
            Picker("펼치는 방법", selection: $settings.expandTrigger) {
                Text("마우스를 올리면").tag(ExpandTrigger.hover)
                Text("클릭하면").tag(ExpandTrigger.click)
            }
            .settingsPicker()
        }
        SettingsRow {
            Text("표시할 화면")
            Spacer()
            Picker("표시할 화면", selection: $settings.displayScope) {
                Text("모든 화면").tag(DisplayScope.all)
                Text("내장 디스플레이만").tag(DisplayScope.builtInOnly)
            }
            .settingsPicker()
        }
    }

    @ViewBuilder
    private var moduleRows: some View {
        ForEach(Self.moduleLabels, id: \.id) { entry in
            SettingsRow(showsDivider: entry.id != Self.moduleLabels.first?.id) {
                Text(entry.label)
                Spacer()
                Toggle(entry.label, isOn: moduleBinding(entry.id))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }
        }
        HookRow(
            hook: hook,
            socketWarning: settings.enabledModules.contains(.claude)
                && claudeModule()?.isListening == false
        )
    }

    private var versionRow: some View {
        HStack {
            Text("버전 \(environment.version)")
            Spacer()
            Button("릴리스 페이지 열기") {
                NSWorkspace.shared.open(AppEnvironment.releasesURL)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(settings.accent.color)
        }
        .padding(.horizontal, 14)
        .frame(height: SettingsStyle.rowHeight)
        .background(SettingsStyle.card, in: .rect(cornerRadius: SettingsStyle.cardRadius))
    }

    private static let moduleLabels: [(id: ModuleID, label: String)] = [
        (.player, "재생 정보"), (.tray, "파일 트레이"), (.claude, "Claude Code 승인"),
        (.system, "시스템 상태"),
    ]

    private func moduleBinding(_ id: ModuleID) -> Binding<Bool> {
        Binding(
            get: { settings.enabledModules.contains(id) },
            set: { isOn in
                settings.enabledModules =
                    isOn
                    ? settings.enabledModules.union([id])
                    : settings.enabledModules.subtracting([id])
            }
        )
    }
}

struct HookRow: View {
    let hook: HookController
    let socketWarning: Bool

    var body: some View {
        SettingsRow {
            Text("Claude Code hook")
                .frame(maxWidth: .infinity, alignment: .leading)
            SecondaryText(statusText)
                .help(hook.settingsPath)
            if hook.blocker == .quarantined {
                SettingsButton(title: "해제 방법") { hook.explainQuarantine() }
            } else {
                SettingsButton(title: hook.status == .notInstalled ? "설치" : "다시 설치") {
                    hook.install()
                }
                .disabled(!hook.canInstall)
            }
            if hook.canUninstall {
                SettingsButton(title: "제거") { hook.uninstall() }
            }
        }
    }

    private var statusText: String {
        let parts = [blockerText, installText].compactMap { $0 }
        let base = parts.joined(separator: " · ")
        return socketWarning ? "\(base) · 소켓을 열지 못함" : base
    }

    private var blockerText: String? {
        switch hook.blocker {
        case .missingExecutable: "topnoty-hook 을 찾을 수 없습니다"
        case .quarantined: "격리 속성 해제 필요"
        case nil: nil
        }
    }

    private var installText: String {
        switch hook.status {
        case .installed: "설치됨 · \(hook.settingsPath)"
        case .outdated: "다시 설치 필요 · \(hook.settingsPath)"
        case .notInstalled: "설치 안 됨"
        case .unreadable(let reason): reason
        }
    }
}
