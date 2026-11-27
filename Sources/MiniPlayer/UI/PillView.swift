import AppKit
import SwiftUI

struct PillView: View {
    @Environment(\.playerPalette) private var palette
    @Bindable var model: PlayerModel
    @Bindable var settings: Settings
    var onClose: () -> Void
    var onSettings: () -> Void

    private var track: PlayerTrack? { model.track }
    private var size: CGSize { settings.size.pillSize }
    private var artworkVisible: Bool { settings.showArtworkPill }
    private var artworkSide: CGFloat { size.height - 20 }
    private var hovered: Bool { model.isPillHovered }
    private var titleSize: CGFloat { settings.size.pillTitleSize }
    private var subtitleSize: CGFloat { settings.size.pillSubtitleSize }

    var body: some View {
        ZStack(alignment: .trailing) {
            palette.glassOverlay
                .clipShape(Capsule())
                .opacity(settings.playerOpacity)
            background
                .frame(width: size.width, height: size.height)
                .opacity(settings.playerOpacity)
            content
            trailingControls
        }
        .frame(width: size.width, height: size.height)
        .clipShape(Capsule())
        .overlay(
            Capsule().strokeBorder(
                LinearGradient(
                    colors: [palette.borderTop, palette.borderBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        )
        .contentShape(Capsule())
        .onHover { model.isPillHovered = $0 }
        .overlay(alignment: .bottom) {
            TapProgressLine(progress: model.progress, visible: hovered) { ratio in
                seek(ratio: ratio)
            }
            .padding(.horizontal, size.height / 2 + 4)
            .padding(.bottom, 1)
            .onHover { model.isHoveringPillControls = $0 }
        }
        .contextMenu {
            Button("Настройки…", action: onSettings)
            Button("Обновить текст песни") { model.reloadLyrics() }
            Divider()
            Button("Скрыть плеер", action: onClose)
        }
        .shadow(color: settings.playerShadow ? palette.shadow.opacity(0.55) : .clear, radius: 20, x: 0, y: 5)
        .onDisappear { model.isHoveringPillControls = false }
    }

    private var background: some View {
        ZStack {
            ArtworkBackdrop(
                image: track?.backdrop,
                darkening: 0.60,
                blurRadius: 42,
                saturation: 1.2,
                style: settings.glassStyle,
                tint: settings.tintWithArtwork
            )
            Capsule().fill(palette.glassOverlay)
            LinearGradient(
                colors: [Color.white.opacity(settings.glassStyle == .light ? 0.22 : 0.08), Color.clear, Color.black.opacity(settings.glassStyle == .light ? 0.02 : 0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            if artworkVisible {
                artwork
            }
            textBlock
            Spacer(minLength: 0)
        }
        .padding(.leading, artworkVisible ? 10 : 20)
        .padding(.trailing, 16)
        .frame(width: size.width, height: size.height, alignment: .leading)
    }

    private var artwork: some View {
        ArtworkView(
            image: track?.artwork,
            side: artworkSide,
            cornerRadius: artworkSide / 2,
            shadow: false
        )
        .overlay {
            if hovered {
                ZStack {
                    Circle().fill(Color.black.opacity(0.28))
                    CloseCircleButton(size: max(22, artworkSide * 0.36), action: onClose)
                        .onHover { model.isHoveringPillControls = $0 }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: hovered)
    }

    private var textBlock: some View {
        VStack(alignment: .leading, spacing: 1) {
            SlidingText(
                text: model.pillPrimaryText,
                font: .system(size: titleSize, weight: .bold),
                color: palette.primary,
                height: titleSize + 7,
                tracking: -0.25,
                shadow: palette.textShadow
            )
            SlidingText(
                text: model.pillSecondaryText,
                font: .system(size: subtitleSize, weight: .semibold),
                color: palette.secondary,
                height: subtitleSize + 5,
                shadow: palette.textShadow.opacity(0.8)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, hovered ? 8 : 0)
    }

    private var trailingControls: some View {
        HStack(spacing: 2) {
            if !artworkVisible {
                CloseCircleButton(size: 22, action: onClose)
                    .padding(.trailing, 2)
            }
            HoverIconButton(
                systemName: "backward.fill",
                pointSize: 15,
                isEnabled: track?.supportsPrevious ?? false
            ) {
                model.previousTrack()
            }
            PlayPauseButton(isPlaying: model.isPlaying, pointSize: 20) {
                model.togglePlayPause()
            }
            HoverIconButton(
                systemName: "forward.fill",
                pointSize: 15,
                isEnabled: track?.supportsNext ?? false
            ) {
                model.nextTrack()
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: size.height)
        .background(
            LinearGradient(
                colors: [Color.clear, palette.controlFade, palette.controlFade],
                startPoint: .leading,
                endPoint: .trailing
            )
            .clipShape(Capsule())
        )
        .opacity(hovered ? 1 : 0)
        .allowsHitTesting(hovered)
        .animation(.easeOut(duration: 0.15), value: hovered)
        .onHover { model.isHoveringPillControls = $0 }
    }

    private func seek(ratio: Double) {
        guard let track, track.duration > 0 else { return }
        model.seek(to: track.duration * min(max(ratio, 0), 1))
    }
}
