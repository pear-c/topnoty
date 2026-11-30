import Testing

@testable import ClaudeBridge

@Suite struct ClaudeBridgeModuleTests {
    @Test func moduleLinks() {
        #expect(String(describing: ClaudeBridge.self) == "ClaudeBridge")
    }
}
