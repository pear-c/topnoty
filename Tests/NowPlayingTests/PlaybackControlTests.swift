import Testing

@testable import NowPlaying

@Suite struct PlaybackControlTests {
    private func info(playing: Bool, commands: [MediaCommand]?) -> NowPlayingInfo {
        NowPlayingInfo(title: "t", isPlaying: playing, supportedCommands: commands)
    }

    private let all = [
        MediaCommand(id: 0), MediaCommand(id: 1), MediaCommand(id: 2),
        MediaCommand(id: 4), MediaCommand(id: 5),
    ]

    @Test func togglePicksPauseWhilePlayingAndPlayWhilePaused() {
        #expect(
            PlaybackControl.commandID(
                for: .togglePlayPause, info: info(playing: true, commands: all)) == 1)
        #expect(
            PlaybackControl.commandID(
                for: .togglePlayPause, info: info(playing: false, commands: all)) == 0)
    }

    @Test func toggleFallsBackToToggleCommand() {
        let onlyToggle = [MediaCommand(id: 2)]
        #expect(
            PlaybackControl.commandID(
                for: .togglePlayPause, info: info(playing: true, commands: onlyToggle)) == 2)
    }

    @Test func skipsAreMappedAndRespectEnabled() {
        let commands = [MediaCommand(id: 4), MediaCommand(id: 5, isEnabled: false)]
        let current = info(playing: true, commands: commands)
        #expect(PlaybackControl.commandID(for: .next, info: current) == 4)
        #expect(PlaybackControl.commandID(for: .previous, info: current) == nil)
    }

    @Test func missingListDefersToAdapterValidation() {
        let current = info(playing: true, commands: nil)
        #expect(PlaybackControl.commandID(for: .next, info: current) == 4)
        #expect(PlaybackControl.commandID(for: .previous, info: current) == 5)
    }

    @Test func buildsSendArguments() {
        #expect(PlaybackControl.arguments(for: 4) == ["send", "4"])
    }
}
