import AppKit
import SwiftUI

enum WindowMetrics {
    /// Transparent space around a card so its soft shadow can be drawn by
    /// SwiftUI instead of the (rectangular) window-server shadow.
    static let shadowMargin: CGFloat = 30
}

enum Theme {
    static let tileCorner: CGFloat = 28
    static let tilePadding: CGFloat = 18
    static let secondary = Color.white.opacity(0.44)
    static let tertiary = Color.white.opacity(0.30)
    static let hairline = Color.white.opacity(0.12)

    static let fallbackTop = Color(red: 0.245, green: 0.195, blue: 0.170)
    static let fallbackBottom = Color(red: 0.105, green: 0.125, blue: 0.160)
}

struct StaticButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    if total >= 3600 {
        return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
    return String(format: "%d:%02d", total / 60, total % 60)
}

enum NoiseTexture {
    static let image: NSImage = {
        let width = 128
        let height = 128
        var bytes = [UInt8](repeating: 128, count: width * height * 4)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let value = UInt8.random(in: 0...255)
            bytes[index] = value
            bytes[index + 1] = value
            bytes[index + 2] = value
            bytes[index + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return NSImage()
        }
        return NSImage(cgImage: image, size: NSSize(width: width, height: height))
    }()
}

struct PlayerPalette {
    let style: GlassStyle
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let icon: Color
    let iconDisabled: Color
    let hoverFill: Color
    let track: Color
    let fill: Color
    let knob: Color
    let borderTop: Color
    let borderBottom: Color
    let hairline: Color
    let sourceFill: Color
    let sourceText: Color
    let closeFill: Color
    let closeIcon: Color
    let settingsFill: Color
    let settingsIcon: Color
    let controlFade: Color
    let glassOverlay: Color
    let shadow: Color
    let artworkBorder: Color
    let placeholderTop: Color
    let placeholderBottom: Color
    let placeholderIcon: Color
    let textShadow: Color

    init(style: GlassStyle) {
        self.style = style
        switch style {
        case .dark:
            primary = .white.opacity(0.98)
            secondary = .white.opacity(0.44)
            tertiary = .white.opacity(0.30)
            icon = .white.opacity(0.92)
            iconDisabled = .white.opacity(0.22)
            hoverFill = .white.opacity(0.10)
            track = .white.opacity(0.16)
            fill = .white.opacity(0.92)
            knob = .white
            borderTop = .white.opacity(0.24)
            borderBottom = .white.opacity(0.06)
            hairline = .white.opacity(0.12)
            sourceFill = .black.opacity(0.24)
            sourceText = .white.opacity(0.78)
            closeFill = .black.opacity(0.42)
            closeIcon = .white.opacity(0.85)
            settingsFill = .black.opacity(0.28)
            settingsIcon = .white.opacity(0.68)
            controlFade = .black.opacity(0.46)
            glassOverlay = .black.opacity(0.08)
            shadow = .black.opacity(0.45)
            artworkBorder = .white.opacity(0.18)
            placeholderTop = .white.opacity(0.14)
            placeholderBottom = .white.opacity(0.05)
            placeholderIcon = .white.opacity(0.35)
            textShadow = .black.opacity(0.38)
        case .regular:
            primary = .white.opacity(0.98)
            secondary = .white.opacity(0.55)
            tertiary = .white.opacity(0.38)
            icon = .white.opacity(0.95)
            iconDisabled = .white.opacity(0.26)
            hoverFill = .white.opacity(0.12)
            track = .white.opacity(0.20)
            fill = .white.opacity(0.95)
            knob = .white
            borderTop = .white.opacity(0.34)
            borderBottom = .white.opacity(0.10)
            hairline = .white.opacity(0.16)
            sourceFill = .black.opacity(0.28)
            sourceText = .white.opacity(0.82)
            closeFill = .black.opacity(0.36)
            closeIcon = .white.opacity(0.90)
            settingsFill = .black.opacity(0.26)
            settingsIcon = .white.opacity(0.74)
            controlFade = .black.opacity(0.38)
            glassOverlay = .black.opacity(0.04)
            shadow = .black.opacity(0.35)
            artworkBorder = .white.opacity(0.22)
            placeholderTop = .white.opacity(0.20)
            placeholderBottom = .white.opacity(0.08)
            placeholderIcon = .white.opacity(0.40)
            textShadow = .black.opacity(0.34)
        case .light:
            primary = .black.opacity(0.87)
            secondary = .black.opacity(0.55)
            tertiary = .black.opacity(0.38)
            icon = .black.opacity(0.80)
            iconDisabled = .black.opacity(0.25)
            hoverFill = .black.opacity(0.07)
            track = .black.opacity(0.14)
            fill = .black.opacity(0.72)
            knob = .black.opacity(0.72)
            borderTop = .white.opacity(0.80)
            borderBottom = .black.opacity(0.08)
            hairline = .black.opacity(0.10)
            sourceFill = .white.opacity(0.40)
            sourceText = .black.opacity(0.72)
            closeFill = .white.opacity(0.58)
            closeIcon = .black.opacity(0.75)
            settingsFill = .white.opacity(0.58)
            settingsIcon = .black.opacity(0.68)
            controlFade = .white.opacity(0.62)
            glassOverlay = .white.opacity(0.18)
            shadow = .black.opacity(0.20)
            artworkBorder = .white.opacity(0.55)
            placeholderTop = .black.opacity(0.10)
            placeholderBottom = .black.opacity(0.04)
            placeholderIcon = .black.opacity(0.32)
            textShadow = .white.opacity(0.55)
        }
    }
}

private struct PlayerPaletteKey: EnvironmentKey {
    static let defaultValue = PlayerPalette(style: .dark)
}

extension EnvironmentValues {
    var playerPalette: PlayerPalette {
        get { self[PlayerPaletteKey.self] }
        set { self[PlayerPaletteKey.self] = newValue }
    }
}

/// A line of text that slides/fades when its content changes. Used by the
/// floating player for both the current lyric and the next one.
struct SlidingText: View {
    var text: String
    var font: Font
    var color: Color
    var height: CGFloat
    var tracking: CGFloat = 0
    var shadow: Color = .clear

    var body: some View {
        ZStack(alignment: .leading) {
            Text(text)
                .font(font)
                .tracking(tracking)
                .foregroundStyle(color)
                .lineLimit(1)
                .truncationMode(.tail)
                .shadow(color: shadow, radius: 5, x: 0, y: 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(text)
                .transition(
                    .asymmetric(
                        insertion: .offset(y: 8).combined(with: .opacity),
                        removal: .offset(y: -8).combined(with: .opacity)
                    )
                )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height, alignment: .leading)
        .clipped()
        .animation(.easeInOut(duration: 0.32), value: text)
    }
}

/// A blurred, darkened copy of the cover. Every state (tile, pill, settings)
/// uses the same backdrop so the whole app feels like it's tinted by the music.
struct ArtworkBackdrop: View {
    var image: NSImage?
    var darkening: Double = 0.5
    var blurRadius: CGFloat = 55
    var saturation: Double = 1.45
    var style: GlassStyle = .dark
    var tint: Bool = true

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                baseGradient

                if tint, let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: blurRadius)
                        .saturation(style == .light ? 1.15 : saturation)
                        .brightness(style == .light ? 0.04 : -0.06)
                        .opacity(artOpacity)
                }

                tintOverlay

                bottomGradient

                RadialGradient(
                    colors: [Color.white.opacity(highlightOpacity), Color.clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.85
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
    }

    private var baseGradient: LinearGradient {
        switch style {
        case .dark:
            return LinearGradient(
                colors: [Theme.fallbackTop, Theme.fallbackBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .regular:
            return LinearGradient(
                colors: [
                    Color(red: 0.31, green: 0.32, blue: 0.35),
                    Color(red: 0.14, green: 0.15, blue: 0.18)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .light:
            return LinearGradient(
                colors: [
                    Color(red: 0.97, green: 0.97, blue: 0.98),
                    Color(red: 0.75, green: 0.77, blue: 0.81)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var artOpacity: Double {
        guard tint else { return 0 }
        switch style {
        case .dark: return 1.0
        case .regular: return 0.82
        case .light: return 0.42
        }
    }

    private var tintOverlay: Color {
        switch style {
        case .dark:
            return Color.black.opacity(darkening)
        case .regular:
            return Color.black.opacity(tint ? 0.30 : 0.10)
        case .light:
            return Color.white.opacity(tint ? 0.56 : 0.20)
        }
    }

    private var bottomGradient: LinearGradient {
        switch style {
        case .dark:
            return LinearGradient(
                colors: [Color.black.opacity(0.04), Color.black.opacity(0.62)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .regular:
            return LinearGradient(
                colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.44)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .light:
            return LinearGradient(
                colors: [Color.white.opacity(0.16), Color.clear, Color.black.opacity(0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private var highlightOpacity: Double {
        switch style {
        case .dark: return 0.13
        case .regular: return 0.18
        case .light: return 0.40
        }
    }
}

struct ArtworkView: View {
    @Environment(\.playerPalette) private var palette
    var image: NSImage?
    var side: CGFloat
    var cornerRadius: CGFloat
    var shadow: Bool = true

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [palette.placeholderTop, palette.placeholderBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.3, weight: .medium))
                        .foregroundStyle(palette.placeholderIcon)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(palette.artworkBorder, lineWidth: 0.75)
        )
        .shadow(color: shadow ? palette.shadow : .clear, radius: shadow ? 22 : 0, x: 0, y: 10)
    }
}

struct CardBorder: View {
    @Environment(\.playerPalette) private var palette
    var cornerRadius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [palette.borderTop, palette.borderBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
    }
}

struct HoverIconButton: View {
    @Environment(\.playerPalette) private var palette
    var systemName: String
    var pointSize: CGFloat
    var isEnabled: Bool = true
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: pointSize, weight: .semibold))
                .foregroundStyle(isEnabled ? (hovering ? palette.primary : palette.icon) : palette.iconDisabled)
                .frame(width: pointSize * 1.9, height: pointSize * 1.9)
                .contentShape(Circle())
                .background(
                    Circle()
                        .fill(hovering && isEnabled ? palette.hoverFill : .clear)
                )
        }
        .buttonStyle(StaticButtonStyle())
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
    }
}

struct PlayPauseButton: View {
    @Environment(\.playerPalette) private var palette
    var isPlaying: Bool
    var pointSize: CGFloat
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: pointSize, weight: .semibold))
                .foregroundStyle(palette.primary)
                .offset(x: isPlaying ? 0 : 1.5)
                .frame(width: pointSize * 1.7, height: pointSize * 1.7)
                .contentShape(Circle())
                .background(
                    Circle()
                        .fill(hovering ? palette.hoverFill : .clear)
                )
        }
        .buttonStyle(StaticButtonStyle())
        .onHover { hovering = $0 }
    }
}

struct CloseCircleButton: View {
    @Environment(\.playerPalette) private var palette
    var size: CGFloat
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(palette.closeIcon.opacity(hovering ? 1 : 0.9))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(palette.closeFill.opacity(hovering ? 1 : 0.85))
                )
                .overlay(
                    Circle().strokeBorder(palette.hairline, lineWidth: 0.5)
                )
        }
        .buttonStyle(StaticButtonStyle())
        .onHover { hovering = $0 }
    }
}

struct SettingsCircleButton: View {
    @Environment(\.playerPalette) private var palette
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(hovering ? palette.primary : palette.settingsIcon)
                .frame(width: 26, height: 26)
                .background(Circle().fill(palette.settingsFill.opacity(hovering ? 1 : 0.9)))
                .overlay(Circle().strokeBorder(palette.hairline, lineWidth: 0.5))
        }
        .buttonStyle(StaticButtonStyle())
        .onHover { hovering = $0 }
    }
}

/// Thin, interactive timeline used in the expanded tile.
struct TimelineScrubber: View {
    @Environment(\.playerPalette) private var palette
    var progress: Double
    var isEnabled: Bool
    var onScrub: (Bool) -> Void
    var onSeek: (Double) -> Void

    @State private var dragProgress: Double?
    @State private var hovering = false

    var body: some View {
        GeometryReader { proxy in
            let value = min(max(dragProgress ?? progress, 0), 1)
            let width = proxy.size.width
            let knobX = min(max(width * value - 4.5, 0), width - 9)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.track)
                    .frame(height: 4)
                Capsule()
                    .fill(palette.fill.opacity(isEnabled ? 1 : 0.35))
                    .frame(width: max(0, width * value), height: 4)
                Circle()
                    .fill(palette.knob)
                    .frame(width: 9, height: 9)
                    .offset(x: knobX)
                    .opacity((hovering || dragProgress != nil) && isEnabled ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isEnabled else { return }
                        onScrub(true)
                        dragProgress = min(max(gesture.location.x / max(width, 1), 0), 1)
                    }
                    .onEnded { gesture in
                        guard isEnabled else { return }
                        let newValue = min(max(gesture.location.x / max(width, 1), 0), 1)
                        onSeek(newValue)
                        dragProgress = nil
                        onScrub(false)
                    }
            )
            .onHover { hovering = $0 }
        }
        .frame(height: 14)
    }
}

/// Non-interactive progress line with an optional tap target, used by the pill.
struct TapProgressLine: View {
    @Environment(\.playerPalette) private var palette
    var progress: Double
    var visible: Bool
    var onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.track)
                    .frame(height: 2)
                Capsule()
                    .fill(palette.fill)
                    .frame(width: max(0, proxy.size.width * min(max(progress, 0), 1)), height: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        let ratio = value.location.x / max(proxy.size.width, 1)
                        onSeek(min(max(ratio, 0), 1))
                    }
            )
            .opacity(visible ? 1 : 0)
            .animation(.easeOut(duration: 0.16), value: visible)
        }
        .frame(height: 12)
    }
}

struct VolumeSlider: View {
    @Environment(\.playerPalette) private var palette
    @Bindable var volume: SystemVolume
    var onInteracting: (Bool) -> Void

    @State private var hovering = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let value = Double(min(max(volume.value, 0), 1))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.track)
                    .frame(height: 3.5)
                Capsule()
                    .fill(palette.fill.opacity(0.72))
                    .frame(width: max(0, width * value), height: 3.5)
                Circle()
                    .fill(palette.knob)
                    .frame(width: 7, height: 7)
                    .offset(x: min(max(width * value - 3.5, 0), width - 7))
                    .opacity(hovering ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        onInteracting(true)
                        volume.set(Float(min(max(gesture.location.x / max(width, 1), 0), 1)))
                    }
                    .onEnded { _ in
                        onInteracting(false)
                    }
            )
            .onHover { hovering = $0 }
        }
        .frame(height: 14)
    }
}

struct AudioOutputButton: View {
    @Environment(\.playerPalette) private var palette
    @Bindable var output: AudioOutputManager
    @State private var hovering = false

    var body: some View {
        ZStack {
            Circle()
                .fill(hovering ? palette.hoverFill : palette.sourceFill)
                .frame(width: 30, height: 30)
            Image(systemName: output.currentDevice?.iconName ?? "speaker.wave.2.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.sourceText)
        }
        .overlay(Circle().strokeBorder(palette.hairline, lineWidth: 0.5))
        .contentShape(Circle())
        .onTapGesture {
            output.showMenu()
        }
        .onHover { hovering = $0 }
        .help("Устройство вывода звука: \(output.currentDevice?.name ?? "системное")")
        .accessibilityElement()
        .accessibilityLabel("Устройство вывода звука")
        .accessibilityAddTraits(.isButton)
    }
}

struct SourcePill: View {
    @Environment(\.playerPalette) private var palette
    var name: String?
    var icon: NSImage?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else {
                    Image(systemName: "waveform")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.sourceText.opacity(0.8))
                }
                Text(name ?? "Системный звук")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.sourceText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(Capsule().fill(palette.sourceFill))
            .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 0.5))
        }
        .buttonStyle(StaticButtonStyle())
    }
}
