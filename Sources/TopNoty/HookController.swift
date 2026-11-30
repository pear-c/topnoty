import ClaudeBridge
import Foundation
import Observation

/// Status and actions behind the settings window's Claude Code hook row.
@MainActor
@Observable
final class HookController {
    /// What the settings file says, read even when installing is blocked.
    enum Status: Equatable {
        case notInstalled
        case installed
        case outdated
        case unreadable(String)
    }

    /// Why installing is refused; removing only edits settings, so it is never blocked.
    enum Blocker: Equatable {
        case missingExecutable
        case quarantined
    }

    private(set) var status: Status = .notInstalled
    private(set) var blocker: Blocker?
    var notice: String?
    @ObservationIgnored private let installer: HookInstaller
    @ObservationIgnored private let executableURL: URL
    /// The app bundle in a release, otherwise the hook binary itself.
    @ObservationIgnored private let appURL: URL

    init(settingsURL: URL, executableURL: URL, appURL: URL) {
        self.executableURL = executableURL
        self.appURL = appURL
        self.installer = HookInstaller(
            settingsURL: settingsURL,
            hookExecutablePath: executableURL.path(percentEncoded: false)
        )
    }

    var settingsPath: String {
        (installer.settingsURL.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
    }

    /// Alert presentation flag; dismissing the alert clears the notice.
    var isShowingNotice: Bool {
        get { notice != nil }
        set { if !newValue { notice = nil } }
    }

    var canInstall: Bool { blocker == nil && !isUnreadable }
    var canUninstall: Bool { status == .installed || status == .outdated }

    private var isUnreadable: Bool {
        if case .unreadable = status { return true }
        return false
    }

    func refresh() {
        blocker = currentBlocker()
        do {
            status = Self.status(from: try installer.status())
        } catch {
            status = .unreadable(Self.describe(error))
        }
    }

    func install() {
        if quarantinedURL != nil {
            explainQuarantine()
            refresh()
            return
        }
        perform("설치했습니다") { try $0.install() }
    }

    func explainQuarantine() {
        notice = Self.quarantineNotice(appURL: appURL)
    }

    private func currentBlocker() -> Blocker? {
        guard
            FileManager.default.isExecutableFile(atPath: executableURL.path(percentEncoded: false))
        else { return .missingExecutable }
        return quarantinedURL == nil ? nil : .quarantined
    }

    private var quarantinedURL: URL? {
        Quarantine.firstQuarantined(in: [appURL, executableURL])
    }

    static func quarantineNotice(appURL: URL) -> String {
        "다운로드한 앱에 격리 속성(\(Quarantine.attributeName))이 남아 있어 hook 을 설치하지 않았습니다. "
            + "이대로 두면 Claude Code 가 hook 을 실행할 때 macOS 가 막습니다. "
            + "터미널에서 아래를 실행한 뒤 다시 설치해 주세요.\n\n"
            + Quarantine.removalCommand(for: appURL)
    }

    func uninstall() {
        perform("제거했습니다") { try $0.uninstall() }
    }

    private func perform(_ done: String, _ action: (HookInstaller) throws -> HookInstallResult) {
        do {
            notice = Self.notice(done, for: try action(installer))
        } catch {
            notice = "settings.json 을 바꾸지 못했습니다 — \(Self.describe(error))"
        }
        refresh()
    }

    private static func status(from status: HookInstallStatus) -> Status {
        switch status {
        case .notInstalled: .notInstalled
        case .installed: .installed
        case .outdated: .outdated
        }
    }

    private static func notice(_ done: String, for result: HookInstallResult) -> String {
        switch result {
        case .unchanged:
            return "바꿀 내용이 없습니다."
        case .changed(let backup?):
            let path = (backup.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
            return "\(done). 원래 파일 사본: \(path)"
        case .changed(nil):
            return "\(done)."
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case HookSettingsError.notJSON:
            return "JSON 형식이 아닙니다. 파일은 그대로 두었습니다."
        case HookSettingsError.unexpectedShape(let detail):
            return "예상과 다른 구조입니다(\(detail)). 파일은 그대로 두었습니다."
        default:
            return error.localizedDescription
        }
    }
}
