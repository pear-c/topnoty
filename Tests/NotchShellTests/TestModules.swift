import Observation
import SwiftUI
import Testing
import TopNotyCore

@MainActor
@Observable
final class StubModule: NotchModule {
    let id: ModuleID
    let title: String
    var hasBadge = false
    var liveActivity: LiveActivity?
    @ObservationIgnored var panel: AnyView = AnyView(Color.clear)
    @ObservationIgnored private(set) var startCount = 0
    @ObservationIgnored private(set) var stopCount = 0

    init(_ id: ModuleID, title: String) {
        self.id = id
        self.title = title
    }

    func makePanel() -> AnyView { panel }
    func start() async { startCount += 1 }
    func stop() { stopCount += 1 }

    func goLive(priority: Int, leading: AnyView, trailing: AnyView, ring: Bool = false) {
        liveActivity = LiveActivity(
            id: id,
            priority: priority,
            leading: leading,
            trailing: trailing,
            showsRing: ring
        )
    }

    func goLive(priority: Int) {
        goLive(priority: priority, leading: AnyView(EmptyView()), trailing: AnyView(EmptyView()))
    }

    static func trio() -> [StubModule] {
        [
            StubModule(.player, title: "재생"), StubModule(.tray, title: "트레이"),
            StubModule(.claude, title: "Claude"),
        ]
    }
}

@MainActor
func makeTestSettings(trigger: ExpandTrigger = .hover) throws -> TopNotySettings {
    let defaults = try #require(
        UserDefaults(suiteName: "topnoty.notchshell.tests.\(UUID().uuidString)"))
    let settings = TopNotySettings(defaults: defaults)
    settings.expandTrigger = trigger
    return settings
}
