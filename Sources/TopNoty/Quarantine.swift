import Darwin
import Foundation

/// Downloaded bundles carry `com.apple.quarantine`; Gatekeeper then kills the hook binary when
/// Claude Code runs it, so the installer refuses until the user removes the attribute.
enum Quarantine {
    static let attributeName = "com.apple.quarantine"

    static func isQuarantined(_ url: URL) -> Bool {
        getxattr(url.path(percentEncoded: false), attributeName, nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// The first of `urls` that carries the attribute, if any.
    static func firstQuarantined(in urls: [URL]) -> URL? {
        urls.first(where: isQuarantined)
    }

    static func removalCommand(for appURL: URL) -> String {
        let path = appURL.path(percentEncoded: false).replacingOccurrences(of: "\"", with: "\\\"")
        return "xattr -dr \(attributeName) \"\(path)\""
    }
}
