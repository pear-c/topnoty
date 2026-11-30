import Testing

@testable import NowPlaying

@Suite struct NowPlayingModuleTests {
    @Test func moduleLinks() {
        #expect(String(describing: NowPlaying.self) == "NowPlaying")
    }
}
