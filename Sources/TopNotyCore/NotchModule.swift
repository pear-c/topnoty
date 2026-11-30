import Observation
import SwiftUI

@MainActor
public protocol NotchModule: AnyObject, Observable {
    var id: ModuleID { get }
    var title: String { get }
    var hasBadge: Bool { get }
    var liveActivity: LiveActivity? { get }
    func makePanel() -> AnyView
    func start() async
    func stop()
}
