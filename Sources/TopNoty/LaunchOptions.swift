import Foundation
import TopNotyCore

/// Development-only switches; release builds ignore every argument.
struct LaunchOptions {
    var claudeSettingsURL: URL?
    var opensSettingsAtLaunch = false
    var settingsSnapshotURL: URL?
    var enabledModulesOverride: Set<ModuleID>?

    static let usage = """
        usage: swift run TopNoty [--hook-settings <settings.json>] [--open-settings]
                                 [--snapshot-settings <file.png>] [--modules player,tray,claude]
        """

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        #if DEBUG
            var iterator = arguments.makeIterator()
            while let flag = iterator.next() {
                switch flag {
                case "--hook-settings": options.claudeSettingsURL = fileURL(iterator.next(), flag)
                case "--open-settings": options.opensSettingsAtLaunch = true
                case "--snapshot-settings":
                    options.settingsSnapshotURL = fileURL(iterator.next(), flag)
                    options.opensSettingsAtLaunch = true
                case "--modules": options.enabledModulesOverride = modules(iterator.next())
                default: fail("unknown option \(flag)")
                }
            }
        #endif
        return options
    }

    private static func fileURL(_ value: String?, _ flag: String) -> URL {
        guard let value, !value.isEmpty else { fail("\(flag) needs a path") }
        return URL(fileURLWithPath: value)
    }

    private static func modules(_ value: String?) -> Set<ModuleID> {
        let names = (value ?? "").split(separator: ",").map(String.init)
        let ids = names.compactMap(ModuleID.init(rawValue:))
        guard ids.count == names.count else { fail("--modules takes player,tray,claude") }
        return Set(ids)
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("\(message)\n\(usage)\n".utf8))
        exit(64)
    }
}
