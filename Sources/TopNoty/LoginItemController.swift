import Foundation
import Observation
import ServiceManagement
import TopNotyCore

/// Launch at login through `SMAppService.mainApp`, which only works for an app bundle.
@MainActor
@Observable
final class LoginItemController {
    private(set) var isEnabled = false
    private(set) var note: String?
    @ObservationIgnored private let isBundled: Bool
    @ObservationIgnored private let settings: TopNotySettings

    init(isBundled: Bool, settings: TopNotySettings) {
        self.isBundled = isBundled
        self.settings = settings
    }

    var isAvailable: Bool { isBundled }

    /// Toggle target; a settable property keeps `Binding(get:set:)` closures out of the view.
    var wantsEnabled: Bool {
        get { isEnabled }
        set { setEnabled(newValue) }
    }

    func refresh() {
        guard isBundled else {
            isEnabled = false
            note = "앱 번들로 실행할 때만 쓸 수 있습니다"
            return
        }
        apply(SMAppService.mainApp.status)
    }

    func setEnabled(_ enabled: Bool) {
        guard isBundled else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            apply(SMAppService.mainApp.status)
        } catch {
            apply(SMAppService.mainApp.status)
            note = "바꾸지 못했습니다 — \(error.localizedDescription)"
        }
    }

    private func apply(_ status: SMAppService.Status) {
        isEnabled = status == .enabled
        settings.launchAtLogin = isEnabled
        switch status {
        case .requiresApproval: note = "시스템 설정 › 로그인 항목에서 허용해 주세요"
        case .notFound: note = "로그인 항목으로 등록할 수 없는 위치입니다"
        case .enabled, .notRegistered: note = nil
        @unknown default: note = nil
        }
    }
}
