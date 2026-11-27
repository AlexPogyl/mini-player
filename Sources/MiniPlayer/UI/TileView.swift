import AppKit
import SwiftUI

struct TileView: View {
    @Environment(\.playerPalette) private var palette
    @Bindable var model: PlayerModel
    @Bindable var settings: Settings
    @Bindable var volume: SystemVolume
    @Bindable var output: AudioOutputManager
    var onSettings: () -> Void
    var onClose: () -> Void

    private var track: PlayerTrack? { model.track }
    private var artworkVisible: Bool { settings.showArtworkTile }
    private var titleSize: CGFloat {
        guard artworkVisible else { return 25 }
        switch settings.size {
        case .small: return 20.5
        case .medium: return 22
        case .large: return 23.5
        }
    }

    private var playSize: CGFloat { settings.size == .small ? 28 : 30 }
    private var skipSize: CGFloat { settings.size == .small ? 20 : 21 }

    var body: some View {
        ZStack {
            ArtworkBackdrop(
                image: track?.backdrop,
                darkening: 0.56,
                style: settings.glassStyle,
                tint: settings.tintWithArtwork
            )
            .opacity(settings.playerOpacity)
            if artworkVisible {
                artworkLayout
            } else {
                compactLayout
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.tileCorner, style: .continuous))
        .overlay(CardBorder(cornerRadius: Theme.tileCorner))
        .overlay(alignment: .bottomTrailing) {
            AudioOutputButton(output: output)
                .padding(.trailing, 14)
                .padding(.bottom, 14)
                .onHover { model.isHoveringTileControls = $0 }
        }
        .shadow(color: settings.playerShadow ? palette.shadow.opacity(0.55) : .clear, radius: 22, x: 0, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: Theme.tileCorner, style: .continuous))
        .onHover { model.isTileHovered = $0 }
        .onDisappear { model.isHoveringTileControls = false }
        .contextMenu {
            Button("Настройки…", action: onSettings)
            Button("Скрыть плеер", action: onClose)
            Divider()
            Button("Обновить текст песни") { model.reloadLyrics() }
        }
        .onAppear { volume.refresh() }
    }

    // MARK: - Layouts

    private var artworkLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            ArtworkView(
                image: track?.artwork,
                side: settings.size.tileWidth - Theme.tilePadding * 2,
                cornerRadius: 20
            )
            .overlay(alignment: .topTrailing) {
                SettingsCircleButton(action: onSettings)
                    .padding(10)
                    .onHover { model.isHoveringTileControls = $0 }
            }

            Spacer(minLength: 14).frame(height: 16)

            titleBlock
            Spacer(minLength: 0).frame(height: 14)
            timeline
            Spacer(minLength: 0).frame(height: 3)
            times
            Spacer(minLength: 0).frame(height: 12)
            transport
            Spacer(minLength: 0).frame(height: 12)
            volumeRow
            Spacer(minLength: 10)
            sourceRow
        }
        .padding(Theme.tilePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var compactLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("СЕЙЧАС ИГРАЕТ")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.5)
                    .foregroundStyle(palette.tertiary)
                Spacer()
                SettingsCircleButton(action: onSettings)
                    .onHover { model.isHoveringTileControls = $0 }
            }
            .frame(height: 26)

            Spacer(minLength: 0).frame(height: 12)
            titleBlock
            Spacer(minLength: 0).frame(height: 18)
            timeline
            Spacer(minLength: 0).frame(height: 3)
            times
            Spacer(minLength: 0).frame(height: 16)
            transport
            Spacer(minLength: 10)
            volumeRow
            Spacer(minLength: 0).frame(height: 12)
            sourceRow
        }
        .padding(Theme.tilePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(track?.title ?? "Ничего не играет")
                .font(.system(size: titleSize, weight: .bold))
                .tracking(-0.35)
                .foregroundStyle(palette.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(track?.subtitle ?? "Запустите музыку в любом приложении")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timeline: some View {
        TimelineScrubber(
            progress: model.progress,
            isEnabled: (track?.duration ?? 0) > 0,
            onScrub: { model.isScrubbing = $0 },
            onSeek: { ratio in
                guard let track else { return }
                model.seek(to: track.duration * ratio)
            }
        )
        .onHover { model.isHoveringTileControls = $0 }
    }

    private var times: some View {
        HStack(spacing: 4) {
            Text(formatTime(model.position))
            Spacer(minLength: 6)
            if let track, track.duration > 0 {
                Text("-\(formatTime(max(0, track.duration - model.position)))")
            } else {
                Text("LIVE")
                    .foregroundStyle(palette.tertiary)
            }
        }
        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
        .monospacedDigit()
        .foregroundStyle(palette.secondary)
    }

    private var transport: some View {
        HStack(spacing: 30) {
            HoverIconButton(
                systemName: "backward.fill",
                pointSize: skipSize,
                isEnabled: track?.supportsPrevious ?? false
            ) {
                model.previousTrack()
            }
            PlayPauseButton(isPlaying: model.isPlaying, pointSize: playSize) {
                model.togglePlayPause()
            }
            HoverIconButton(
                systemName: "forward.fill",
                pointSize: skipSize,
                isEnabled: track?.supportsNext ?? false
            ) {
                model.nextTrack()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .onHover { model.isHoveringTileControls = $0 }
    }

    @ViewBuilder
    private var volumeRow: some View {
        if volume.isAvailable {
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.secondary.opacity(0.85))
                VolumeSlider(volume: volume) { model.isScrubbing = $0 }
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.secondary.opacity(0.85))
            }
            .frame(height: 14)
            .onHover { model.isHoveringTileControls = $0 }
        } else {
            Color.clear.frame(height: 14)
        }
    }

    private var sourceRow: some View {
        HStack {
            Spacer(minLength: 0)
            SourcePill(name: track?.appName, icon: track?.appIcon) {
                model.activateSourceApp()
            }
            .help("Открыть \(track?.appName ?? "приложение-источник")")
            .onHover { model.isHoveringTileControls = $0 }
            Spacer(minLength: 0)
        }
    }
}
