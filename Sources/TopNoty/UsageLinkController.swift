import ClaudeBridge
import Foundation
import Observation
import TopNotyCore

/// Status and actions behind the settings window's «한도 표시 (statusLine 연결)» row. Claude
/// Code's settings are read only on `refresh()` (window shown) and written only from the row.
@MainActor
@Observable
final class UsageLinkController {
    enum Status: Equatable {
        case notLinked
        case linked
        /// Wanted, but the wrapper is gone or points at another copy of the app.
        case needsRelink
        case unreadable(String)
    }

    private(set) var status: Status = .notLinked
    private(set) var wrappedCommand: String?
    var notice: String?
    @ObservationIgnored private let settings: TopNotySettings
    @ObservationIgnored private let installer: StatusLineInstaller
    @ObservationIgnored private let executableURL: URL
    @ObservationIgnored private let appURL: URL
    @ObservationIgnored private let reportBroken: @MainActor (Bool) -> Void

    init(
        settings: TopNotySettings, settingsURL: URL, executableURL: URL, appURL: URL,
        reportBroken: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        self.settings = settings
        self.executableURL = executableURL
        self.appURL = appURL
        self.reportBroken = reportBroken
        self.installer = StatusLineInstaller(
            settingsURL: settingsURL, hookExecutablePath: executableURL.path(percentEncoded: false))
    }

    /// Toggle target; a settable property keeps `Binding(get:set:)` closures out of the view.
    var wantsLinked: Bool {
        get { status == .linked || status == .needsRelink }
        set { newValue ? link() : unlink() }
    }

    var isShowingNotice: Bool {
        get { notice != nil }
        set { if !newValue { notice = nil } }
    }

    func refresh() {
        do {
            let link = try installer.status()
            if link != .notLinked { settings.showsUsageLimits = true }
            status = Self.status(link: link, wanted: settings.showsUsageLimits)
            wrappedCommand = link == .notLinked ? nil : try installer.wrappedCommand()
        } catch {
            status = .unreadable(HookController.describe(error))
            wrappedCommand = nil
        }
        reportBroken(status == .needsRelink)
    }

    func link() {
        guard
            FileManager.default.isExecutableFile(atPath: executableURL.path(percentEncoded: false))
        else {
            notice = "topnoty-hook 을 찾을 수 없어 연결하지 않았습니다."
            return refresh()
        }
        if Quarantine.firstQuarantined(in: [appURL, executableURL]) != nil {
            notice = HookController.quarantineNotice(appURL: appURL)
            return refresh()
        }
        perform("연결했습니다") { try $0.link() }
    }

    /// A wrapper that could not be removed is found again by `refresh()`, which turns the flag
    /// back on.
    func unlink() {
        settings.showsUsageLimits = false
        perform("연결을 해제하고 원래 statusLine 으로 되돌렸습니다") { try $0.unlink() }
    }

    private func perform(
        _ done: String, _ action: (StatusLineInstaller) throws -> HookInstallResult
    ) {
        do {
            notice = HookController.notice(done, for: try action(installer))
        } catch {
            notice = "settings.json 을 바꾸지 못했습니다 — \(HookController.describe(error))"
        }
        refresh()
    }

    static func status(link: StatusLineLink, wanted: Bool) -> Status {
        switch link {
        case .linked: .linked
        case .outdated: .needsRelink
        case .notLinked: wanted ? .needsRelink : .notLinked
        }
    }
}
