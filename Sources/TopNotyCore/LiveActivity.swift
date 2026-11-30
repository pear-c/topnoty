import SwiftUI

public struct LiveActivity: Identifiable {
    public let id: ModuleID
    public let priority: Int
    public let leading: AnyView
    public let trailing: AnyView
    public let showsRing: Bool

    public init(
        id: ModuleID,
        priority: Int,
        leading: AnyView,
        trailing: AnyView,
        showsRing: Bool = false
    ) {
        self.id = id
        self.priority = priority
        self.leading = leading
        self.trailing = trailing
        self.showsRing = showsRing
    }

    public static func highestPriority(in activities: [LiveActivity]) -> LiveActivity? {
        activities.max { $0.priority < $1.priority }
    }
}

public enum LiveActivityPriority {
    public static let trayDrag = 300
    public static let claudeApproval = 200
    public static let nowPlaying = 100
    public static let systemAlert = 50
}
