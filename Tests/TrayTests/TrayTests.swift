import Testing

@testable import Tray

@Suite struct TrayModuleTests {
    @Test func moduleLinks() {
        #expect(String(describing: Tray.self) == "Tray")
    }
}
