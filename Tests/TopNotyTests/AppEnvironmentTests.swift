import Foundation
import Testing

@testable import TopNoty

@Suite struct AppEnvironmentTests {
    private func environment(bundled: Bool) -> AppEnvironment {
        AppEnvironment(
            isBundled: bundled,
            bundleURL: URL(fileURLWithPath: "/Applications/TopNoty.app", isDirectory: true),
            executableDirectory: URL(
                fileURLWithPath: "/Applications/TopNoty.app/Contents/MacOS", isDirectory: true),
            resourceDirectory: URL(
                fileURLWithPath: "/Applications/TopNoty.app/Contents/Resources", isDirectory: true),
            claudeSettingsURL: URL(fileURLWithPath: "/tmp/settings.json"),
            version: "0.1.0"
        )
    }

    @Test func bundledPathsFollowBundleLayout() {
        let bundled = environment(bundled: true)

        #expect(
            bundled.hookExecutableURL.path(percentEncoded: false)
                == "/Applications/TopNoty.app/Contents/MacOS/topnoty-hook")
        #expect(
            bundled.adapterPaths.script.path(percentEncoded: false)
                == "/Applications/TopNoty.app/Contents/Resources/mediaremote-adapter.pl")
        #expect(
            bundled.adapterPaths.framework.path(percentEncoded: false)
                .hasPrefix(
                    "/Applications/TopNoty.app/Contents/Resources/MediaRemoteAdapter.framework"))
        #expect(bundled.appURL.path(percentEncoded: false).hasPrefix("/Applications/TopNoty.app"))
    }

    @Test func unbundledQuarantineTargetIsHookBinary() {
        let development = environment(bundled: false)

        #expect(development.appURL == development.hookExecutableURL)
    }

    @Test func developmentAdapterIsFoundAboveBuildConfiguration() {
        let debug = URL(
            fileURLWithPath: "/work/topnoty/.build/arm64-apple-macosx/debug", isDirectory: true)

        #expect(
            AppEnvironment.developmentAdapterDirectory(from: debug).path(percentEncoded: false)
                .hasPrefix("/work/topnoty/.build/adapter"))
    }

    @Test func developmentAdapterFallsBackNextToExecutable() {
        let loose = URL(fileURLWithPath: "/opt/topnoty/bin", isDirectory: true)

        #expect(
            AppEnvironment.developmentAdapterDirectory(from: loose).path(percentEncoded: false)
                .hasPrefix("/opt/topnoty/bin/adapter"))
    }

    @Test func swiftRunBuildIsNotTreatedAsBundle() {
        let resolved = AppEnvironment.resolve(bundle: .main, options: LaunchOptions())

        #expect(!resolved.isBundled || Bundle.main.bundleURL.pathExtension == "app")
        #expect(
            resolved.claudeSettingsURL.path(percentEncoded: false).contains("/.claude/") == false)
    }
}
