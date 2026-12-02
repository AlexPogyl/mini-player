import AppKit
import Observation

enum PlayerPresentation {
    case statusOnly
    case tile
    case pill
}

struct PlayerTrack {
    let id: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var artwork: NSImage?
    var backdrop: NSImage?
    var appName: String?
    var appIcon: NSImage?
    var bundleIdentifier: String?
    var processIdentifier: pid_t?
    var supportsNext: Bool
    var supportsPrevious: Bool
    var supportsSeek: Bool

    var subtitle: String {
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let album = album.trimmingCharacters(in: .whitespacesAndNewlines)
        if artist.isEmpty { return album }
        if album.isEmpty { return artist }
        return "\(artist) — \(album)"
    }
}

@MainActor
@Observable
final class PlayerModel {
    private(set) var track: PlayerTrack?
    private(set) var isPlaying = false
    private(set) var position: TimeInterval = 0
    private(set) var lyricLines: [LyricLine] = []
    private(set) var lyricIndex: Int?
    private(set) var lyricsSource: String?
    private(set) var lyricsAreEstimated = false
    private(set) var lyricsInstrumental = false
    private(set) var isLyricsLoading = false
    private(set) var showTrackInfo = true

    var presentation: PlayerPresentation = .statusOnly {
        didSet {
            guard presentation != oldValue else { return }
            updateTimer()
        }
    }

    var isPillHovered = false
    var isTileHovered = false
    var isHoveringPillControls = false
    var isHoveringTileControls = false
    var isScrubbing = false

    @ObservationIgnored let settings: Settings
    @ObservationIgnored var onCommand: ((MediaCommand) -> Void)?
    @ObservationIgnored var onSessionChanged: (() -> Void)?
    @ObservationIgnored var onSessionEnded: (() -> Void)?
    @ObservationIgnored var onTrackChanged: (() -> Void)?

    @ObservationIgnored private var anchorElapsed: TimeInterval = 0
    @ObservationIgnored private var anchorDate = Date()
    @ObservationIgnored private var rate: Double = 0
    @ObservationIgnored private var revealDeadline = Date()
    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsQuery: LyricsQuery?
    @ObservationIgnored private var seekGuardUntil = Date.distantPast
    @ObservationIgnored private var appInfoCache: [String: (name: String?, icon: NSImage?)] = [:]
    @ObservationIgnored private var demoMode = false
    @ObservationIgnored private var pauseGraceTask: Task<Void, Never>?
    @ObservationIgnored private var pauseGraceDeadline: Date?
    @ObservationIgnored private var pauseGraceClearsSession = false

    /// While paused / between tracks, the menu bar item and floating player
    /// stay alive for this long, so a short gap before the next track does not
    /// tear down the mini player.
    static let pauseHideDelay: TimeInterval = 15

    init(settings: Settings) {
        self.settings = settings
        Log.trimIfNeeded()
    }

    // MARK: - Session

    var isSessionAvailable: Bool { track != nil }

    var isInPauseGrace: Bool {
        guard let deadline = pauseGraceDeadline else { return false }
        return Date() < deadline
    }

    var shouldShowStatusItem: Bool {
        guard track != nil else { return false }
        if settings.hideWhenPaused && !isPlaying { return isInPauseGrace }
        return true
    }

    var progress: Double {
        guard let track, track.duration > 0 else { return 0 }
        return min(max(position / track.duration, 0), 1)
    }

    var currentLine: LyricLine? {
        guard let lyricIndex, lyricLines.indices.contains(lyricIndex) else { return nil }
        return lyricLines[lyricIndex]
    }

    var nextLine: LyricLine? {
        guard let lyricIndex else { return nil }
        let next = lyricIndex + 1
        guard lyricLines.indices.contains(next) else { return nil }
        return lyricLines[next]
    }

    var isShowingLyrics: Bool {
        guard settings.lyricsEnabled, !showTrackInfo, !lyricsInstrumental,
              let lyricIndex, lyricLines.indices.contains(lyricIndex) else { return false }
        if settings.lyricsMode == .onHoverTitle && isPillHovered {
            return false
        }
        return !lyricLines[lyricIndex].text.isEmpty
    }

    var pillPrimaryText: String {
        guard let track else { return "" }
        if isShowingLyrics, let line = currentLine { return line.text }
        return track.title
    }

    var pillSecondaryText: String {
        guard let track else { return "" }
        if lyricsInstrumental { return "Инструментал" }
        if isShowingLyrics {
            if let next = nextLine { return next.text }
            return track.subtitle
        }
        return track.subtitle
    }

    // MARK: - Incoming state

    func apply(_ snapshot: NowPlayingSnapshot) {
        if demoMode { return }
        if snapshot.isEmpty {
            schedulePauseGrace(clearsSession: true)
            return
        }
        cancelPauseGrace()
        guard let title = snapshot.title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return
        }

        let artist = snapshot.artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = snapshot.album?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let identity = "\(title)\u{1F}\(artist)"
        let isNewTrack = track?.id != identity

        if isNewTrack {
            var created = PlayerTrack(
                id: identity,
                title: title,
                artist: artist,
                album: album,
                duration: snapshot.duration,
                artwork: snapshot.artwork,
                backdrop: snapshot.backdrop,
                appName: nil,
                appIcon: nil,
                bundleIdentifier: nil,
                processIdentifier: snapshot.processIdentifier,
                supportsNext: snapshot.supportsNext,
                supportsPrevious: snapshot.supportsPrevious,
                supportsSeek: snapshot.supportsSeek
            )
            let info = resolveApp(bundleID: snapshot.parentBundleIdentifier ?? snapshot.bundleIdentifier,
                                  processIdentifier: snapshot.processIdentifier)
            created.appName = info.name
            created.appIcon = info.icon
            created.bundleIdentifier = snapshot.parentBundleIdentifier ?? snapshot.bundleIdentifier
            track = created
            Log.info("Track: \(title) — \(artist) [\(info.name ?? "?")], playing=\(snapshot.isPlaying)")

            lyricLines = []
            lyricIndex = nil
            lyricsSource = nil
            lyricsAreEstimated = false
            lyricsInstrumental = false
            isLyricsLoading = settings.lyricsEnabled
            showTrackInfo = true
            revealDeadline = Date().addingTimeInterval(1.0)
            position = max(0, snapshot.elapsed)
            anchorElapsed = position
            anchorDate = snapshot.timestamp
            rate = snapshot.isPlaying ? max(0.25, snapshot.playbackRate) : 0
            seekGuardUntil = .distantPast
            onTrackChanged?()
            fetchLyrics()
        } else {
            var updated = track!
            updated.title = title
            updated.artist = artist
            updated.album = album
            updated.duration = snapshot.duration
            updated.supportsNext = snapshot.supportsNext
            updated.supportsPrevious = snapshot.supportsPrevious
            updated.supportsSeek = snapshot.supportsSeek
            if let artwork = snapshot.artwork {
                updated.artwork = artwork
                updated.backdrop = snapshot.backdrop
            }
            let bundle = snapshot.parentBundleIdentifier ?? snapshot.bundleIdentifier
            if bundle != updated.bundleIdentifier || snapshot.processIdentifier != updated.processIdentifier {
                let info = resolveApp(bundleID: bundle, processIdentifier: snapshot.processIdentifier)
                updated.appName = info.name
                updated.appIcon = info.icon
                updated.bundleIdentifier = bundle
                updated.processIdentifier = snapshot.processIdentifier
            }
            track = updated
        }

        isPlaying = snapshot.isPlaying
        if !snapshot.isPlaying {
            schedulePauseGrace(clearsSession: false)
        }

        if Date() >= seekGuardUntil {
            anchorElapsed = snapshot.elapsed
            anchorDate = snapshot.timestamp
            rate = snapshot.isPlaying ? max(0.25, snapshot.playbackRate) : 0
            var computed = snapshot.elapsed
            if snapshot.isPlaying {
                let delta = max(0, Date().timeIntervalSince(snapshot.timestamp))
                computed += delta * rate
            }
            position = clamp(computed, duration: snapshot.duration)
            updateLyricIndex()
        }

        updateTimer()
        onSessionChanged?()
    }

    func clearSession() {
        cancelPauseGrace()
        guard track != nil else {
            if presentation != .statusOnly {
                presentation = .statusOnly
                onSessionEnded?()
            }
            return
        }
        Log.info("Session ended")
        lyricsTask?.cancel()
        lyricsTask = nil
        lyricsQuery = nil
        track = nil
        isPlaying = false
        position = 0
        lyricLines = []
        lyricIndex = nil
        lyricsSource = nil
        lyricsAreEstimated = false
        lyricsInstrumental = false
        isLyricsLoading = false
        showTrackInfo = true
        isPillHovered = false
        isTileHovered = false
        isHoveringPillControls = false
        isHoveringTileControls = false
        if presentation != .statusOnly {
            presentation = .statusOnly
            onSessionEnded?()
        }
        updateTimer()
        onSessionChanged?()
    }

    // MARK: - Pause grace

    private func schedulePauseGrace(clearsSession: Bool) {
        guard settings.hideWhenPaused, track != nil else {
            if clearsSession {
                clearSession()
            }
            return
        }

        isPlaying = false
        rate = 0
        anchorElapsed = position
        anchorDate = Date()

        if let deadline = pauseGraceDeadline {
            // Already waiting: only upgrade (pause -> session end) without
            // restarting the 15 seconds on every empty snapshot.
            if clearsSession {
                pauseGraceClearsSession = true
            }
            if Date() < deadline {
                updateTimer()
                onSessionChanged?()
                return
            }
        }

        pauseGraceTask?.cancel()
        pauseGraceDeadline = Date().addingTimeInterval(Self.pauseHideDelay)
        pauseGraceClearsSession = clearsSession
        pauseGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.pauseHideDelay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.finishPauseGrace()
        }
        updateTimer()
        onSessionChanged?()
    }

    private func cancelPauseGrace() {
        pauseGraceTask?.cancel()
        pauseGraceTask = nil
        pauseGraceDeadline = nil
        pauseGraceClearsSession = false
    }

    private func finishPauseGrace() {
        guard let deadline = pauseGraceDeadline, Date() >= deadline else { return }
        let clears = pauseGraceClearsSession
        pauseGraceDeadline = nil
        pauseGraceTask = nil
        pauseGraceClearsSession = false
        if clears {
            clearSession()
        } else {
            if settings.hideMiniPlayerOnPause, presentation != .statusOnly {
                presentation = .statusOnly
                onSessionEnded?()
            }
            onSessionChanged?()
        }
    }

    // MARK: - Clock

    private func computedPosition() -> TimeInterval {
        guard isPlaying else { return anchorElapsed }
        let delta = max(0, Date().timeIntervalSince(anchorDate))
        return clamp(anchorElapsed + delta * max(0, rate), duration: track?.duration ?? 0)
    }

    private func clamp(_ value: TimeInterval, duration: TimeInterval) -> TimeInterval {
        var result = max(0, value)
        if duration > 0 {
            result = min(result, duration)
        }
        return result
    }

    private func updateTimer() {
        let needed = presentation != .statusOnly
        if needed {
            if tickTimer == nil {
                let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.tick() }
                }
                RunLoop.main.add(timer, forMode: .common)
                tickTimer = timer
            }
            tick()
        } else {
            tickTimer?.invalidate()
            tickTimer = nil
        }
    }

    private func tick() {
        guard let track else { return }
        if isPlaying {
            position = computedPosition()
        }
        if showTrackInfo && Date() >= revealDeadline {
            showTrackInfo = false
        }
        if track.duration > 0 && position > track.duration {
            position = track.duration
        }
        updateLyricIndex()
    }

    // MARK: - Controls

    func togglePlayPause() {
        guard track != nil else { return }
        isPlaying.toggle()
        anchorElapsed = position
        anchorDate = Date()
        rate = isPlaying ? 1 : 0
        seekGuardUntil = Date().addingTimeInterval(0.6)
        onCommand?(.togglePlayPause)
        updateTimer()
    }

    func nextTrack() {
        guard track?.supportsNext == true else { return }
        showTrackInfo = true
        onCommand?(.next)
    }

    func previousTrack() {
        guard track?.supportsPrevious == true else { return }
        showTrackInfo = true
        onCommand?(.previous)
    }

    func seek(to time: TimeInterval) {
        guard let track else { return }
        let target = clamp(time, duration: track.duration)
        position = target
        anchorElapsed = target
        anchorDate = Date()
        rate = isPlaying ? 1 : 0
        seekGuardUntil = Date().addingTimeInterval(0.8)
        onCommand?(.seek(target))
        updateLyricIndex(force: true)
    }

    func activateSourceApp() {
        guard let track else { return }

        let bundle = normalizedSourceBundle(for: track)
        var target: NSRunningApplication?

        if let bundle {
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
                .filter { !$0.isTerminated }
            target = apps.first(where: { $0.activationPolicy == .regular }) ?? apps.first
        }

        if target == nil, let name = track.appName?.lowercased(), !name.isEmpty {
            target = NSWorkspace.shared.runningApplications.first { app in
                guard !app.isTerminated else { return false }
                let localized = app.localizedName?.lowercased() ?? ""
                return localized == name || localized.contains(name) || name.contains(localized)
            }
        }

        if target == nil, let pid = track.processIdentifier {
            target = NSRunningApplication(processIdentifier: pid)
        }

        if let app = target {
            if app.isHidden {
                app.unhide()
            }
            app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            let activeBundle = app.bundleIdentifier ?? bundle
            Log.info("Activate source: \(app.localizedName ?? "?") [\(activeBundle ?? "?")]")
            if let activeBundle {
                openSourceByBundle(activeBundle)
            }
            return
        }

        if let bundle {
            Log.info("Open source by bundle: \(bundle)")
            openSourceByBundle(bundle)
            return
        }

        if let name = track.appName, let bundle = Self.knownBundleID(for: name) {
            Log.info("Open source by known bundle: \(bundle)")
            openSourceByBundle(bundle)
        }
    }

    private func normalizedSourceBundle(for track: PlayerTrack) -> String? {
        if let bundle = track.bundleIdentifier, !bundle.isEmpty {
            return bundle
        }
        if let name = track.appName {
            return Self.knownBundleID(for: name)
        }
        return nil
    }

    private static func knownBundleID(for name: String) -> String? {
        let lower = name.lowercased()
        if lower.contains("яндекс") || lower.contains("yandex") {
            return "ru.yandex.desktop.music"
        }
        if lower.contains("spotify") {
            return "com.spotify.client"
        }
        if lower.contains("apple music") || lower.contains("музыка") {
            return "com.apple.Music"
        }
        if lower.contains("safari") {
            return "com.apple.Safari"
        }
        if lower.contains("chrome") {
            return "com.google.Chrome"
        }
        if lower.contains("firefox") {
            return "org.mozilla.firefox"
        }
        return nil
    }

    /// `NSRunningApplication.activate` does not reliably unhide/reopen apps
    /// whose windows are hidden (e.g. Yandex Music). `open -b <bundle id>` goes
    /// through LaunchServices and brings the app and its window to front.
    private func openSourceByBundle(_ bundle: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-b", bundle]
        do {
            try process.run()
            Log.info("LaunchServices open -b \(bundle)")
        } catch {
            Log.error("open -b \(bundle): \(error.localizedDescription)")
        }
    }

    // MARK: - Lyrics

    /// Immediately re-applies the current offset to the current playback
    /// position and shows the resulting lyric line. Used by the "Подстроить
    /// текст сейчас" button so the user can hear/see whether the offset fits.
    func resyncLyricsNow() {
        showTrackInfo = false
        revealDeadline = .distantPast
        if lyricLines.isEmpty {
            if settings.lyricsEnabled, track != nil {
                refreshLyricsIfNeeded()
            }
            return
        }
        updateLyricIndex(force: true)
        Log.info("Lyrics resync: position=\(String(format: "%.2f", position)) offset=\(String(format: "%.2f", settings.lyricsOffset)) index=\(lyricIndex.map(String.init) ?? "nil")")
    }

    func refreshLyricsIfNeeded() {
        guard settings.lyricsEnabled, let track, lyricLines.isEmpty, !lyricsInstrumental else { return }
        let query = LyricsQuery(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        if lyricsQuery == query, isLyricsLoading { return }
        fetchLyrics()
    }

    private func fetchLyrics() {
        guard settings.lyricsEnabled, let track else {
            isLyricsLoading = false
            return
        }
        let query = LyricsQuery(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        lyricsQuery = query
        lyricsTask?.cancel()
        isLyricsLoading = true
        let trackID = track.id

        lyricsTask = Task { [weak self] in
            let document = await LyricsService.shared.document(for: query)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.track?.id == trackID, self.lyricsQuery == query else { return }
                self.install(document, query: query)
            }
        }
    }

    private func install(_ document: LyricsDocument, query: LyricsQuery) {
        isLyricsLoading = false
        lyricsSource = document.source
        lyricsInstrumental = document.instrumental
        lyricsAreEstimated = false

        if !document.lines.isEmpty {
            lyricLines = document.lines
        } else if document.instrumental {
            lyricLines = []
        } else if settings.useUnsyncedLyrics,
                  document.plainLines.count >= 3,
                  query.duration > 30 {
            lyricLines = Self.estimate(lines: document.plainLines, duration: query.duration)
            lyricsAreEstimated = true
        } else {
            lyricLines = []
        }

        updateLyricIndex(force: true)
        onSessionChanged?()
    }

    private static func estimate(lines: [String], duration: TimeInterval) -> [LyricLine] {
        let usable = lines.enumerated().filter { !$0.element.isEmpty }
        guard !usable.isEmpty else { return [] }
        let start = min(7, duration * 0.06)
        let end = duration * 0.97
        let step = max(0.8, (end - start) / Double(usable.count))
        return usable.enumerated().map { index, element in
            LyricLine(id: index, time: start + Double(index) * step, text: element.element)
        }
    }

    private func updateLyricIndex(force: Bool = false) {
        guard !lyricLines.isEmpty else {
            if lyricIndex != nil { lyricIndex = nil }
            return
        }
        let time = position + settings.lyricsOffset
        var low = 0
        var high = lyricLines.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lyricLines[mid].time <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        let newIndex = found
        if force || newIndex != lyricIndex {
            lyricIndex = newIndex
        }
    }

    func reloadLyrics() {
        guard settings.lyricsEnabled, let track else { return }
        let query = LyricsQuery(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        lyricsTask?.cancel()
        lyricsQuery = query
        lyricLines = []
        lyricIndex = nil
        lyricsSource = nil
        lyricsAreEstimated = false
        lyricsInstrumental = false
        isLyricsLoading = true
        let trackID = track.id
        lyricsTask = Task { [weak self] in
            await LyricsService.shared.invalidate(query)
            let document = await LyricsService.shared.document(for: query)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.track?.id == trackID, self.lyricsQuery == query else { return }
                self.install(document, query: query)
            }
        }
    }

    func settingsDidChange() {
        if settings.hideWhenPaused {
            if !isPlaying, track != nil, pauseGraceDeadline == nil {
                schedulePauseGrace(clearsSession: false)
            }
        } else {
            cancelPauseGrace()
        }
        if settings.lyricsEnabled {
            refreshLyricsIfNeeded()
        }
        updateLyricIndex(force: true)
    }

    // MARK: - Debug

    func debugInstallDemoTrack() {
        let cover = Bundle.main.url(forResource: "DemoCover", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }
        let icon = Bundle.main.url(forResource: "DemoAppIcon", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }

        demoMode = true
        lyricsTask?.cancel()
        lyricsTask = nil
        lyricsQuery = nil
        track = PlayerTrack(
            id: "demo.midnight-signals",
            title: "Midnight Signals",
            artist: "Nova Lane",
            album: "Paper Satellites",
            duration: 227,
            artwork: cover,
            backdrop: cover,
            appName: "Aurora Music",
            appIcon: icon,
            bundleIdentifier: "com.example.aurora",
            processIdentifier: nil,
            supportsNext: true,
            supportsPrevious: true,
            supportsSeek: true
        )
        isPlaying = true
        position = 68
        anchorElapsed = 68
        anchorDate = Date()
        rate = 1
        seekGuardUntil = .distantPast
        lyricLines = [
            LyricLine(id: 0, time: 0, text: "The city hums beneath the wires"),
            LyricLine(id: 1, time: 8, text: "We trade the daylight for the fire"),
            LyricLine(id: 2, time: 16, text: "A paper satellite above"),
            LyricLine(id: 3, time: 24, text: "Is sending back the words we love"),
            LyricLine(id: 4, time: 32, text: "Midnight signals, stay with me"),
            LyricLine(id: 5, time: 40, text: "Static turning into melody"),
            LyricLine(id: 6, time: 48, text: "Every shadow learns to glow"),
            LyricLine(id: 7, time: 56, text: "On the road we used to know"),
            LyricLine(id: 8, time: 64, text: "If the morning takes the sky"),
            LyricLine(id: 9, time: 72, text: "We'll be echoes passing by"),
            LyricLine(id: 10, time: 80, text: "Hold the frequency tonight"),
            LyricLine(id: 11, time: 88, text: "We are paper satellites")
        ]
        lyricIndex = nil
        lyricsSource = "demo"
        lyricsAreEstimated = false
        lyricsInstrumental = false
        isLyricsLoading = false
        showTrackInfo = false
        revealDeadline = .distantPast
        updateLyricIndex(force: true)
        updateTimer()
        onSessionChanged?()
        onTrackChanged?()
        Log.info("Demo track installed")
    }

    func debugInjectLyrics() {
        let texts = [
            "One, two, three",
            "We on go, we on go, we on go, we on go",
            "Let 'em know, let 'em know, let 'em know",
            "We on go, we on go, we on go",
            "Let 'em know, let 'em know, let 'em know",
            "Must be the braids on her head tight",
            "Say I gotta lower tone, but I'm sayin' shit with my chest, right?",
            "I'm on go like I'm bustin' through red lights",
            "No competition for me",
            "Rappin' with clones, they talkin' big on t'em songs",
            "They really little with me",
            "We on go, we on go, we on go"
        ]
        lyricLines = texts.enumerated().map { index, text in
            LyricLine(id: index, time: Double(index) * 3.5, text: text)
        }
        lyricIndex = nil
        lyricsSource = "demo"
        lyricsAreEstimated = false
        lyricsInstrumental = false
        showTrackInfo = false
        updateLyricIndex(force: true)
        onSessionChanged?()
    }

    func debugClearInjectedLyrics() {
        lyricLines = []
        lyricIndex = nil
        lyricsSource = nil
        lyricsAreEstimated = false
        lyricsInstrumental = false
        showTrackInfo = true
        onSessionChanged?()
    }

    // MARK: - App info

    private func resolveApp(bundleID: String?, processIdentifier: pid_t?) -> (name: String?, icon: NSImage?) {
        let running = processIdentifier.flatMap { NSRunningApplication(processIdentifier: $0) }
        let bundle = bundleID ?? running?.bundleIdentifier
        if let bundle, let cached = appInfoCache[bundle] {
            return cached
        }
        var name = running?.localizedName
        var icon = running?.icon
        if let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            if name == nil {
                name = FileManager.default.displayName(atPath: url.path)
                    .replacingOccurrences(of: ".app", with: "")
            }
            if icon == nil {
                icon = NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        if let bundle {
            appInfoCache[bundle] = (name, icon)
        }
        return (name, icon)
    }
}
