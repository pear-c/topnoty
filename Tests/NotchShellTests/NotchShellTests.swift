import Testing

@testable import NotchShell

@Suite struct NotchShellModuleTests {
    @Test func moduleLinks() {
        #expect(String(describing: NotchShell.self) == "NotchShell")
    }
}
