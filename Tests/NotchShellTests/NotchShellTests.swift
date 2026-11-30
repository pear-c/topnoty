import Testing
import TopNotyCore

@testable import NotchShell

@MainActor
@Suite struct NotchShellTests {
    @Test func stopCancelsModuleStartTasks() async throws {
        let module = SuspendingModule()
        let shell = NotchShell(modules: [module], settings: try makeTestSettings()) {}

        shell.start()
        shell.stop()

        var results: [Bool] = []
        for await wasCancelled in module.finished { results.append(wasCancelled) }
        #expect(results == [true])
        #expect(shell.panelFrames.isEmpty)
    }
}
