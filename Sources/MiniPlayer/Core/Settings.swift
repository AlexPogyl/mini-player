import Foundation
import Observation

enum PlayerSize: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Маленький"
        case .medium: return "Средний"
        case .large: return "Большой"
        }
    }

    var pillSize: CGSize {
        switch self {
        case .small: return CGSize(width: 360, height: 72)
        case .medium: return CGSize(width: 430, height: 86)
        case .large: return CGSize(width: 510, height: 100)
        }
    }

    var tileWidth: CGFloat {
        switch self {
        case .small: return 310
        case .medium: return 350
        case .large: return 390
        }
    }

    func tileHeight(showArtwork: Bool) -> CGFloat {
        showArtwork ? tileWidth + 240 : 324
    }

    func tileSize(showArtwork: Bool) -> CGSize {
        CGSize(width: tileWidth, height: tileHeight(showArtwork: showArtwork))
    }

    var pillArtworkSide: CGFloat { pillSize.height - 20 }

    var pillTitleSize: CGFloat {
        switch self {
        case .small: return 15
        case .medium: return 17
        case .large: return 19
        }
    }

    var pillSubtitleSize: CGFloat {
        switch self {
        case .small: return 11.5
        case .medium: return 12.5
        case .large: return 13.5
        }
    }
}

enum GlassStyle: String, CaseIterable, Identifiable {
    case light
    case regular
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return "Светлое"
        case .regular: return "Обычное"
        case .dark: return "Тёмное"
        }
    }

    var icon: String {
        switch self {
        case .light: return "sun.max.fill"
        case .regular: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        }
    }
}

enum LyricsMode: String, CaseIterable, Identifiable {
    case off
    case on
    case onHoverTitle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Выкл"
        case .on: return "Текст"
        case .onHoverTitle: return "Текст + название"
        }
    }

    var detail: String {
        switch self {
        case .off:
            return "В мини-плеере всегда показывается трек и исполнитель."
        case .on:
            return "Первую секунду — трек и исполнитель, затем синхронный текст."
        case .onHoverTitle:
            return "Как «Текст», но при наведении на мини-плеер снова показывается трек и исполнитель."
        }
    }
}

@MainActor
@Observable
final class Settings {
    static let shared = Settings()

    private enum Key {
        static let size = "player.size"
        static let artworkMenuBar = "artwork.menuBar"
        static let artworkTile = "artwork.tile"
        static let artworkPill = "artwork.pill"
        static let lyricsMode = "lyrics.mode"
        static let lyricsEnabledLegacy = "lyrics.enabled"
        static let unsyncedLyrics = "lyrics.unsynced"
        static let glassStyle = "appearance.glass"
        static let tintWithArtwork = "appearance.tint"
        static let playerOpacity = "appearance.opacity"
        static let playerShadow = "appearance.shadow"
        static let audioReactiveEQ = "eq.audioReactive"
        static let hideWhenPaused = "player.hideWhenPaused"
        static let hideMiniPlayerOnPause = "player.hideMiniPlayerOnPause"
        static let lyricsOffset = "lyrics.offset"
        static let pillX = "pill.x"
        static let pillY = "pill.y"
        static let pillHasPosition = "pill.hasPosition"
        static let hasCompletedOnboarding = "app.onboarded"
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored var onChange: (() -> Void)?

    var size: PlayerSize {
        didSet {
            defaults.set(size.rawValue, forKey: Key.size)
            onChange?()
        }
    }

    var showArtworkMenuBar: Bool {
        didSet {
            defaults.set(showArtworkMenuBar, forKey: Key.artworkMenuBar)
            onChange?()
        }
    }

    var showArtworkTile: Bool {
        didSet {
            defaults.set(showArtworkTile, forKey: Key.artworkTile)
            onChange?()
        }
    }

    var showArtworkPill: Bool {
        didSet {
            defaults.set(showArtworkPill, forKey: Key.artworkPill)
            onChange?()
        }
    }

    var lyricsMode: LyricsMode {
        didSet {
            defaults.set(lyricsMode.rawValue, forKey: Key.lyricsMode)
            onChange?()
        }
    }

    var lyricsEnabled: Bool { lyricsMode != .off }

    var glassStyle: GlassStyle {
        didSet {
            defaults.set(glassStyle.rawValue, forKey: Key.glassStyle)
            onChange?()
        }
    }

    var tintWithArtwork: Bool {
        didSet {
            defaults.set(tintWithArtwork, forKey: Key.tintWithArtwork)
            onChange?()
        }
    }

    var playerOpacity: Double {
        didSet {
            let clamped = min(1, max(0.45, playerOpacity))
            if clamped != playerOpacity {
                playerOpacity = clamped
                return
            }
            defaults.set(playerOpacity, forKey: Key.playerOpacity)
            onChange?()
        }
    }

    var playerShadow: Bool {
        didSet {
            defaults.set(playerShadow, forKey: Key.playerShadow)
            onChange?()
        }
    }

    var audioReactiveEQ: Bool {
        didSet {
            defaults.set(audioReactiveEQ, forKey: Key.audioReactiveEQ)
            onChange?()
        }
    }

    var useUnsyncedLyrics: Bool {
        didSet {
            defaults.set(useUnsyncedLyrics, forKey: Key.unsyncedLyrics)
            onChange?()
        }
    }

    var hideWhenPaused: Bool {
        didSet {
            defaults.set(hideWhenPaused, forKey: Key.hideWhenPaused)
            onChange?()
        }
    }

    var hideMiniPlayerOnPause: Bool {
        didSet {
            defaults.set(hideMiniPlayerOnPause, forKey: Key.hideMiniPlayerOnPause)
            onChange?()
        }
    }

    var lyricsOffset: Double {
        didSet {
            defaults.set(lyricsOffset, forKey: Key.lyricsOffset)
            onChange?()
        }
    }

    var pillPosition: CGPoint? {
        get {
            guard defaults.bool(forKey: Key.pillHasPosition) else { return nil }
            return CGPoint(x: defaults.double(forKey: Key.pillX),
                           y: defaults.double(forKey: Key.pillY))
        }
        set {
            if let newValue {
                defaults.set(true, forKey: Key.pillHasPosition)
                defaults.set(newValue.x, forKey: Key.pillX)
                defaults.set(newValue.y, forKey: Key.pillY)
            } else {
                defaults.set(false, forKey: Key.pillHasPosition)
            }
        }
    }

    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Key.hasCompletedOnboarding) }
        set { defaults.set(newValue, forKey: Key.hasCompletedOnboarding) }
    }

    private init() {
        if let raw = defaults.string(forKey: Key.size), let size = PlayerSize(rawValue: raw) {
            self.size = size
        } else {
            self.size = .medium
        }
        self.showArtworkMenuBar = defaults.object(forKey: Key.artworkMenuBar) as? Bool ?? true
        self.showArtworkTile = defaults.object(forKey: Key.artworkTile) as? Bool ?? true
        self.showArtworkPill = defaults.object(forKey: Key.artworkPill) as? Bool ?? true
        if let raw = defaults.string(forKey: Key.lyricsMode), let mode = LyricsMode(rawValue: raw) {
            self.lyricsMode = mode
        } else {
            let legacy = defaults.object(forKey: Key.lyricsEnabledLegacy) as? Bool ?? true
            self.lyricsMode = legacy ? .on : .off
        }
        self.useUnsyncedLyrics = defaults.object(forKey: Key.unsyncedLyrics) as? Bool ?? true
        self.hideWhenPaused = defaults.object(forKey: Key.hideWhenPaused) as? Bool ?? false
        self.hideMiniPlayerOnPause = defaults.object(forKey: Key.hideMiniPlayerOnPause) as? Bool ?? false
        self.lyricsOffset = defaults.object(forKey: Key.lyricsOffset) as? Double ?? 0
        self.playerOpacity = min(1, max(0.45, defaults.object(forKey: Key.playerOpacity) as? Double ?? 1))
        self.playerShadow = defaults.object(forKey: Key.playerShadow) as? Bool ?? true
        if let raw = defaults.string(forKey: Key.glassStyle), let style = GlassStyle(rawValue: raw) {
            self.glassStyle = style
        } else {
            self.glassStyle = .dark
        }
        self.tintWithArtwork = defaults.object(forKey: Key.tintWithArtwork) as? Bool ?? true
        self.audioReactiveEQ = defaults.object(forKey: Key.audioReactiveEQ) as? Bool ?? true
    }
}
