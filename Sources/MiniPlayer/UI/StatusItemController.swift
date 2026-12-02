import AppKit

final class MenuBarPlayerView: NSView {
    var artwork: NSImage? {
        didSet { needsDisplay = true }
    }
    var isPlaying: Bool = false {
        didSet {
            guard isPlaying != oldValue else { return }
            if isPlaying { startTimer() } else { stopTimer() }
            needsDisplay = true
        }
    }
    var showArtwork: Bool = false {
        didSet { needsDisplay = true }
    }
    var debugFill = false {
        didSet { needsDisplay = true }
    }
    private(set) var isReactive = false
    private(set) var liveLevels: [CGFloat] = []
    private var lastLiveLevel = Date.distantPast

    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?

    private var timer: Timer?
    private var phase: Double = 0
    private var hovering = false
    private var trackingAreaRef: NSTrackingArea?

    private let barSeeds: [(speed: Double, offset: Double)] = [
        (1.00, 0.0),
        (1.36, 1.3),
        (0.86, 2.5),
        (1.52, 0.8),
        (1.12, 3.2)
    ]

    override var isFlipped: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let tracking = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        trackingAreaRef = tracking
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?()
        } else {
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func startTimer() {
        guard timer == nil else { return }
        let newTimer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.phase += 0.16
            self.needsDisplay = true
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        timer?.invalidate()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current else { return }
        context.imageInterpolation = .high

        if debugFill {
            NSColor.systemRed.setFill()
            bounds.fill()
        }

        if hovering {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 6, yRadius: 6).fill()
        }

        let height = bounds.height
        var x: CGFloat = 4

        if showArtwork, let artwork {
            let side: CGFloat = 18
            let rect = NSRect(x: 2, y: (height - side) / 2, width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
            clip.addClip()
            artwork.draw(
                in: rect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: false,
                hints: [.interpolation: NSImageInterpolation.high.rawValue]
            )
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.22).setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25), xRadius: 5, yRadius: 5)
            border.lineWidth = 0.5
            border.stroke()
            x = 24
        }

        let barCount = 5
        let barWidth: CGFloat = 2.3
        let gap: CGFloat = 2.6
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * gap
        let available = bounds.width - x - 4
        let startX = x + max(0, (available - totalWidth) / 2)

        let color = NSColor.labelColor
        for index in 0..<barCount {
            let barHeight = heightForBar(index)
            let rect = NSRect(
                x: startX + CGFloat(index) * (barWidth + gap),
                y: (height - barHeight) / 2,
                width: barWidth,
                height: barHeight
            )
            color.withAlphaComponent(isPlaying ? 0.95 : 0.42).setFill()
            NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
        }
    }

    func setReactiveLevels(_ levels: [CGFloat]?) {
        isReactive = levels != nil
        liveLevels = levels ?? []
        if levels != nil {
            lastLiveLevel = Date()
        }
        needsDisplay = true
    }

    private func heightForBar(_ index: Int) -> CGFloat {
        // If the main queue is blocked (e.g. while dragging the settings
        // window), live levels stop arriving. Fall back to the synthetic
        // animation instead of freezing the bars.
        let liveIsFresh = Date().timeIntervalSince(lastLiveLevel) < 0.45
        if isPlaying, isReactive, liveIsFresh, liveLevels.indices.contains(index) {
            let level = min(max(liveLevels[index], 0), 1)
            return 3 + CGFloat(level) * 14
        }
        if !isPlaying {
            let paused: [CGFloat] = [5, 8, 10, 6, 8]
            return paused[index % paused.count]
        }
        let seed = barSeeds[index % barSeeds.count]
        let wave = 0.5 + 0.5 * sin(phase * seed.speed + seed.offset)
        let wave2 = 0.5 + 0.5 * sin(phase * seed.speed * 0.57 + seed.offset * 1.9)
        let normalized = 0.64 * wave + 0.36 * wave2
        return 4 + CGFloat(normalized) * 12
    }
}

@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let view: MenuBarPlayerView
    private let settings: Settings

    var onClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?

    private var lastPrimaryClick = Date.distantPast
    private var lastSecondaryClick = Date.distantPast

    static weak var current: StatusItemController?

    init(settings: Settings) {
        self.settings = settings
        statusItem = NSStatusBar.system.statusItem(withLength: 30)
        view = MenuBarPlayerView(frame: NSRect(x: 0, y: 0, width: 30, height: NSStatusBar.system.thickness))
        statusItem.length = 30

        if let button = statusItem.button {
            button.title = ""
            button.image = nil
            button.addSubview(view)
            view.frame = button.bounds
            view.autoresizingMask = [.width, .height]
            button.setAccessibilityLabel("Mini Player")
        }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        view.onClick = { [weak self] in self?.handlePrimaryClick() }
        view.onRightClick = { [weak self] in self?.handleSecondaryClick() }

        statusItem.isVisible = false
        Self.current = self
    }

    func logState() {
        let button = statusItem.button
        Log.info("STATUS isVisible=\(statusItem.isVisible) length=\(statusItem.length) button=\(button.map { NSStringFromRect($0.frame) } ?? "nil") bounds=\(button.map { NSStringFromRect($0.bounds) } ?? "nil") window=\(button?.window.map { NSStringFromRect($0.frame) } ?? "nil") viewFrame=\(NSStringFromRect(view.frame)) superview=\(view.superview != nil) window=\(view.window != nil) hidden=\(view.isHidden) alpha=\(view.alphaValue) needsDisplay=\(view.needsDisplay)")
    }

    func setDebugFill(_ enabled: Bool) {
        view.debugFill = enabled
        view.needsDisplay = true
    }

    func update(track: PlayerTrack?, isPlaying: Bool, isInPauseGrace: Bool = false) {
        let shouldShow = track != nil && (!settings.hideWhenPaused || isPlaying || isInPauseGrace)
        if statusItem.isVisible != shouldShow {
            Log.info("Status item visible=\(shouldShow) width=\(statusItem.length) frame=\(NSStringFromRect(statusItem.button?.window?.frame ?? .zero)) (track=\(track?.title ?? "nil"), playing=\(isPlaying), hidePaused=\(settings.hideWhenPaused), grace=\(isInPauseGrace))")
            statusItem.isVisible = shouldShow
        }
        guard shouldShow, let track else {
            view.isPlaying = false
            return
        }

        let hasArtwork = settings.showArtworkMenuBar && track.artwork != nil
        view.showArtwork = hasArtwork
        view.artwork = hasArtwork ? track.artwork : nil
        view.isPlaying = isPlaying
        view.toolTip = [track.title, track.artist].filter { !$0.isEmpty }.joined(separator: " — ")

        let width: CGFloat = hasArtwork ? 50 : 30
        if statusItem.length != width {
            statusItem.length = width
        }
        if let button = statusItem.button {
            if view.superview !== button {
                button.addSubview(view)
            }
            view.frame = NSRect(x: 0, y: 0, width: width, height: max(button.bounds.height, 22))
        }
    }

    func screenFrame() -> NSRect? {
        guard statusItem.isVisible,
              let button = statusItem.button,
              let window = button.window else { return nil }
        let rectInWindow = button.convert(button.bounds, to: nil)
        return window.convertToScreen(rectInWindow)
    }

    func setReactiveLevels(_ levels: [CGFloat]?) {
        view.setReactiveLevels(levels)
    }

    func pulse() {
        // A tiny visual acknowledgement when the floating player collapses.
        view.needsDisplay = true
    }

    @objc private func statusButtonClicked(_ sender: Any?) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            handleSecondaryClick()
        } else {
            handlePrimaryClick()
        }
    }

    private func handlePrimaryClick() {
        let now = Date()
        guard now.timeIntervalSince(lastPrimaryClick) > 0.3 else { return }
        lastPrimaryClick = now
        Log.info("Status item primary click")
        onClick?()
    }

    private func handleSecondaryClick() {
        let now = Date()
        guard now.timeIntervalSince(lastSecondaryClick) > 0.3 else { return }
        lastSecondaryClick = now
        Log.info("Status item secondary click")
        showMenu()
    }

    private func showMenu() {
        guard let menu = menuProvider?(), let button = statusItem.button else { return }
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: button.bounds.height + 4),
            in: button
        )
    }
}
