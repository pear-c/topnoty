import SwiftUI
import TopNotyCore

struct NoteChip: View {
    let accent: Color

    var body: some View {
        Image(systemName: "music.note")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(accent)
            .frame(width: 20, height: 20)
            .background(NotchColor.surface1, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)
    }
}

struct EqualizerBars: View {
    private static let baseHeights: [CGFloat] = [8, 14, 6, 11]
    private static let phases: [Double] = [0, 0.25, 0.5, 0.75]

    let isPlaying: Bool
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !isPlaying || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<Self.baseHeights.count, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accent)
                        .frame(width: 3, height: Self.baseHeights[index] * scale(time, index))
                }
            }
            .frame(height: 14, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }

    private func scale(_ time: Double, _ index: Int) -> CGFloat {
        guard isPlaying, !reduceMotion else { return 1 }
        let cycle = time / NotchTiming.equalizerPeriod + Self.phases[index]
        return 0.35 + 0.65 * (0.5 - 0.5 * cos(2 * .pi * cycle))
    }
}

struct NowPlayingPanel: View {
    let module: NowPlayingModule

    var body: some View {
        let state = module.state
        Group {
            if let info = state.info {
                PlayerContent(module: module, info: info)
            } else if state.availability == .unavailable {
                PlayerEmptyState(
                    title: "재생 정보를 가져올 수 없습니다",
                    detail: "앱을 다시 실행하면 다시 시도합니다"
                )
            } else {
                PlayerEmptyState(
                    title: "재생 중인 미디어가 없습니다",
                    detail: "음악이나 영상을 재생하면 여기에 표시됩니다"
                )
            }
        }
        .frame(width: NotchMetrics.panelSize.width, height: NotchMetrics.panelSize.height)
        .background(NotchColor.background)
        .foregroundStyle(NotchColor.text1)
        .onAppear { module.panelVisibilityChanged(true) }
        .onDisappear { module.panelVisibilityChanged(false) }
    }
}

private struct PlayerEmptyState: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note")
                .font(.system(size: 24))
                .foregroundStyle(NotchColor.text3)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(NotchColor.text2)
        }
    }
}

private struct PlayerContent: View {
    let module: NowPlayingModule
    let info: NowPlayingInfo

    var body: some View {
        HStack(spacing: 18) {
            AlbumArt(image: module.state.artwork, accent: module.settings.accent.color)
            VStack(alignment: .leading, spacing: 10) {
                TrackText(info: info, sourceName: module.state.sourceName)
                ProgressRow(module: module, info: info)
                Controls(module: module, isPlaying: info.isPlaying)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct AlbumArt: View {
    let image: NSImage?
    let accent: Color

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "music.note").font(.system(size: 32)).foregroundStyle(accent)
                    Text("앨범 아트").font(.system(size: 10)).foregroundStyle(NotchColor.text3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(NotchColor.surface1)
            }
        }
        .frame(width: 128, height: 128)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
    }
}

private struct TrackText: View {
    let info: NowPlayingInfo
    let sourceName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let sourceName {
                Text(sourceName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColor.text3)
            }
            Text(info.title).font(.system(size: 18, weight: .bold))
            let subtitle = [info.artist, info.album].compactMap { $0 }.filter { !$0.isEmpty }
            if !subtitle.isEmpty {
                Text(subtitle.joined(separator: " — "))
                    .font(.system(size: 13))
                    .foregroundStyle(NotchColor.text2)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ProgressRow: View {
    let module: NowPlayingModule
    let info: NowPlayingInfo

    var body: some View {
        let state = module.state
        HStack(spacing: 10) {
            Text(TimeLabel.format(state.elapsed))
            ProgressBar(fraction: state.progress, accent: module.settings.accent.color)
            Text(info.duration.map(TimeLabel.format) ?? "--:--")
        }
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(NotchColor.text3)
    }
}

private struct ProgressBar: View {
    let fraction: Double
    let accent: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(NotchColor.surface2)
                Capsule().fill(accent).frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

private struct Controls: View {
    let module: NowPlayingModule
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 10) {
            SkipButton(
                symbol: "backward.end.fill", label: "이전 곡", action: .previous, module: module)
            Button {
                module.perform(.togglePlayPause)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.black)
                    .frame(width: 40, height: 40)
                    .background(Color.white, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!module.canPerform(.togglePlayPause))
            .accessibilityLabel(isPlaying ? "일시정지" : "재생")
            SkipButton(symbol: "forward.end.fill", label: "다음 곡", action: .next, module: module)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SkipButton: View {
    let symbol: String
    let label: String
    let action: PlaybackAction
    let module: NowPlayingModule

    var body: some View {
        Button {
            module.perform(action)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!module.canPerform(action))
        .opacity(module.canPerform(action) ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}
