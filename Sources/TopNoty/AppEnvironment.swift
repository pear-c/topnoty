import AppKit
import ClaudeBridge
import NowPlaying

/// Where the app finds its helpers and files, in a bundle or in a `swift run` build.
struct AppEnvironment {
    static let releasesURL = URL(string: "https://github.com/pear-c/topnoty/releases")!
    static let developmentVersion = "0.1.0"
    static let hookExecutableName = "topnoty-hook"
    static let adapterScriptName = "mediaremote-adapter.pl"
    static let adapterFrameworkName = "MediaRemoteAdapter.framework"

    let isBundled: Bool
    let bundleURL: URL
    let executableDirectory: URL
    let resourceDirectory: URL
    let claudeSettingsURL: URL
    let version: String

    /// Bundle: `Contents/MacOS/topnoty-hook`. `swift run`: the sibling product in `.build/<config>/`.
    var hookExecutableURL: URL {
        executableDirectory.appending(path: Self.hookExecutableName, directoryHint: .notDirectory)
    }

    /// What `xattr -dr` should target: the `.app` in a release, the hook binary otherwise.
    var appURL: URL { isBundled ? bundleURL : hookExecutableURL }

    var adapterPaths: AdapterPaths {
        AdapterPaths(
            script: resourceDirectory.appending(
                path: Self.adapterScriptName, directoryHint: .notDirectory),
            framework: resourceDirectory.appending(
                path: Self.adapterFrameworkName, directoryHint: .isDirectory)
        )
    }

    static func resolve(bundle: Bundle, options: LaunchOptions) -> AppEnvironment {
        let executable = bundle.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        let executableDirectory = executable.resolvingSymlinksInPath().deletingLastPathComponent()
        let isBundled = bundle.bundleURL.pathExtension == "app"
        let resources =
            isBundled
            ? bundle.resourceURL ?? executableDirectory
            : developmentAdapterDirectory(from: executableDirectory)
        return AppEnvironment(
            isBundled: isBundled,
            bundleURL: bundle.bundleURL,
            executableDirectory: executableDirectory,
            resourceDirectory: resources,
            claudeSettingsURL: options.claudeSettingsURL ?? defaultClaudeSettingsURL(),
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                ?? developmentVersion
        )
    }

    /// `.build/adapter/` written by `scripts/build-adapter.sh`, found above `.build/<config>/`.
    static func developmentAdapterDirectory(from executableDirectory: URL) -> URL {
        var directory = executableDirectory
        while directory.pathComponents.count > 1 {
            if directory.lastPathComponent == ".build" {
                return directory.appending(path: "adapter", directoryHint: .isDirectory)
            }
            directory.deleteLastPathComponent()
        }
        return executableDirectory.appending(path: "adapter", directoryHint: .isDirectory)
    }

    private static func defaultClaudeSettingsURL() -> URL {
        #if DEBUG
            // Development builds never read or write the real ~/.claude/settings.json (I3).
            FileManager.default.temporaryDirectory
                .appending(path: "topnoty-dev/settings.json", directoryHint: .notDirectory)
        #else
            HookInstaller.userSettingsURL(home: FileManager.default.homeDirectoryForCurrentUser)
        #endif
    }
}
