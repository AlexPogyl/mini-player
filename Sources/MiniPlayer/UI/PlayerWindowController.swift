import AppKit
import SwiftUI

final class PlayerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PlayerWindowController {
    static let shared = PlayerWindowController()

    let panel: PlayerPanel
    private var hostingView: NSHostingView<PlayerRootView>?
    private var model: PlayerModel?
    private var settings: Settings?
    private var volume: SystemVolume?
    private var audioOutput: AudioOutputManager?

    var statusItemFrameProvider: (() -> NSRect?)?
    var onOpenSettings: (() -> Void)?

    private var transitionID = 0
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var keyMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?

    private init() {
        panel = PlayerPanel(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 86),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.isRestorable = false
        panel.acceptsMouseMovedEvents = true
        panel.worksWhenModal = true

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            Task { @MainActor in
                if self.model?.presentation == .tile {
                    self.hideTile()
                }
            }
        }
    }

    func configure(model: PlayerModel, settings: Settings, volume: SystemVolume, audioOutput: AudioOutputManager) {
        self.model = model
        self.settings = settings
        self.volume = volume
        self.audioOutput = audioOutput

        let root = PlayerRootView(
            model: model,
            settings: settings,
            volume: volume,
            output: audioOutput,
            coordinator: self
        )
        let hosting = FirstMouseHostingView(rootView: root)
        let initialSize = windowSize(forCard: NSSize(width: 430, height: 86))
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView = hosting
        panel.contentView = hosting
        panel.setContentSize(initialSize)
    }

    var panelFrame: NSRect { panel.frame }

    // MARK: - Tile

    func toggleTile() {
        guard let model, model.track != nil else { return }
        if model.presentation == .tile {
            hideTile()
        } else {
            showTile()
        }
    }

    func showTile() {
        guard let model, model.track != nil else {
            Log.info("showTile ignored (no track)")
            return
        }
        _ = nextTransition()
        let size = tileSize()
        let frame = tileFrame(size: size)

        model.isPillHovered = false
        model.presentation = .tile
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        Log.info("showTile frame=\(NSStringFromRect(panel.frame)) visible=\(panel.isVisible) alpha=\(panel.alphaValue)")
        installDismissMonitors()
    }

    func hideTile() {
        guard let model, model.presentation == .tile else {
            removeDismissMonitors()
            return
        }
        let id = nextTransition()
        removeDismissMonitors()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            self?.finishTileHide(id: id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            Task { @MainActor in self?.finishTileHide(id: id) }
        }
    }

    private func finishTileHide(id: Int) {
        guard transitionID == id else { return }
        model?.presentation = .statusOnly
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    func hideTileImmediately() {
        guard let model else { return }
        _ = nextTransition()
        removeDismissMonitors()
        if model.presentation == .tile {
            model.presentation = .statusOnly
        }
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    // MARK: - Floating pill

    func detachToPill(around mouse: CGPoint) {
        guard let model, model.track != nil else { return }
        _ = nextTransition()
        removeDismissMonitors()
        model.isPillHovered = false
        model.presentation = .pill

        let cardSize = pillSize()
        let physicalSize = windowSize(forCard: cardSize)
        let origin = CGPoint(x: mouse.x - physicalSize.width / 2, y: mouse.y - physicalSize.height / 2)
        panel.setFrame(NSRect(origin: origin, size: physicalSize), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    func showPill() {
        guard let model, model.track != nil else { return }
        _ = nextTransition()
        removeDismissMonitors()
        model.isPillHovered = false
        model.presentation = .pill

        let cardSize = pillSize()
        let cardOrigin = settings?.pillPosition ?? defaultPillCardOrigin(size: cardSize)
        let cardRect = NSRect(origin: cardOrigin, size: cardSize)
        let frame = clampPillWindow(forCard: cardRect)
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    func hidePillToMenuBar() {
        guard let model, model.presentation == .pill else { return }
        savePillPosition()
        let id = nextTransition()
        removeDismissMonitors()
        model.isPillHovered = false

        let frame = panel.frame
        let statusFrame = statusItemFrameProvider?()
        let target: CGPoint
        if let statusFrame {
            target = CGPoint(
                x: statusFrame.midX - frame.width / 2,
                y: statusFrame.midY - frame.height / 2
            )
        } else if let screen = panel.screen ?? NSScreen.main {
            target = CGPoint(
                x: screen.visibleFrame.midX - frame.width / 2,
                y: screen.visibleFrame.maxY - frame.height / 2
            )
        } else {
            target = frame.origin
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(NSRect(origin: target, size: frame.size), display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            self?.finishPillHide(id: id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            Task { @MainActor in self?.finishPillHide(id: id) }
        }
    }

    private func finishPillHide(id: Int) {
        guard transitionID == id else { return }
        panel.orderOut(nil)
        panel.alphaValue = 1
        model?.presentation = .statusOnly
        model?.isPillHovered = false
    }

    func hidePillImmediately() {
        guard let model else { return }
        _ = nextTransition()
        removeDismissMonitors()
        model.isPillHovered = false
        if model.presentation == .pill {
            model.presentation = .statusOnly
        }
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    func hideForSessionEnd() {
        _ = nextTransition()
        removeDismissMonitors()
        model?.isScrubbing = false
        model?.isPillHovered = false
        panel.orderOut(nil)
        panel.alphaValue = 1
    }

    func movePanel(to origin: CGPoint) {
        guard model?.presentation == .pill else { return }
        panel.setFrameOrigin(origin)
    }

    func commitPillPosition() {
        guard let settings else { return }
        let card = cardFrame(fromWindow: panel.frame)
        let frame = clampPillWindow(forCard: card)
        if frame.origin != panel.frame.origin {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
        settings.pillPosition = cardFrame(fromWindow: frame).origin
    }

    func updateSize() {
        guard let model, let settings else { return }
        switch model.presentation {
        case .tile:
            let size = tileSize()
            let frame = tileFrame(size: size)
            panel.setFrame(frame, display: true, animate: true)
            panel.invalidateShadow()
        case .pill:
            let cardSize = pillSize()
            let oldCard = cardFrame(fromWindow: panel.frame)
            let proposed = NSRect(
                origin: CGPoint(x: oldCard.midX - cardSize.width / 2, y: oldCard.midY - cardSize.height / 2),
                size: cardSize
            )
            let frame = clampPillWindow(forCard: proposed)
            panel.setFrame(frame, display: true, animate: true)
            panel.invalidateShadow()
            settings.pillPosition = cardFrame(fromWindow: frame).origin
        case .statusOnly:
            break
        }
    }

    func openSettings() {
        onOpenSettings?()
    }

    // MARK: - Geometry

    func tileSize() -> CGSize {
        guard let settings else { return CGSize(width: 350, height: 590) }
        return settings.size.tileSize(showArtwork: settings.showArtworkTile)
    }

    func pillSize() -> CGSize {
        settings?.size.pillSize ?? CGSize(width: 430, height: 86)
    }

    private func tileFrame(size: CGSize) -> NSRect {
        let statusFrame = statusItemFrameProvider?()
        let screen = statusFrame.flatMap { screenContaining(point: CGPoint(x: $0.midX, y: $0.midY)) }
            ?? screenContaining(point: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        let margin = WindowMetrics.shadowMargin
        let anchorX = statusFrame?.midX ?? NSEvent.mouseLocation.x
        var x = anchorX - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        var y = visible.maxY - margin - size.height
        y = max(y, visible.minY + 8)
        let card = NSRect(origin: CGPoint(x: x, y: y), size: size)
        return windowFrame(forCard: card)
    }

    private func defaultPillCardOrigin(size: CGSize) -> CGPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        return CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY + 110
        )
    }

    private func clampPillWindow(forCard card: NSRect) -> NSRect {
        let screen = screenContaining(point: CGPoint(x: card.midX, y: card.midY))
            ?? panel.screen
            ?? NSScreen.main
        guard let screen else { return windowFrame(forCard: card) }
        let visible = screen.visibleFrame
        var adjusted = card
        if visible.width > card.width {
            adjusted.origin.x = min(max(card.origin.x, visible.minX + 8), visible.maxX - card.width - 8)
        }
        if visible.height > card.height {
            adjusted.origin.y = min(max(card.origin.y, visible.minY + 8), visible.maxY - card.height - 8)
        }
        return windowFrame(forCard: adjusted)
    }

    private func screenContaining(point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func savePillPosition() {
        guard let settings else { return }
        settings.pillPosition = cardFrame(fromWindow: panel.frame).origin
    }

    private func windowSize(forCard card: CGSize) -> CGSize {
        CGSize(
            width: card.width + WindowMetrics.shadowMargin * 2,
            height: card.height + WindowMetrics.shadowMargin * 2
        )
    }

    private func windowFrame(forCard card: NSRect) -> NSRect {
        card.insetBy(dx: -WindowMetrics.shadowMargin, dy: -WindowMetrics.shadowMargin)
    }

    private func cardFrame(fromWindow window: NSRect) -> NSRect {
        window.insetBy(dx: WindowMetrics.shadowMargin, dy: WindowMetrics.shadowMargin)
    }

    // MARK: - Animations

    @discardableResult
    private func nextTransition() -> Int {
        transitionID += 1
        return transitionID
    }

    // MARK: - Outside clicks

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let point = NSEvent.mouseLocation
            DispatchQueue.main.async {
                self?.handleOutsideClick(point)
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            self?.handleOutsideClick(NSEvent.mouseLocation)
            return event
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.hideTile()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handleOutsideClick(_ point: CGPoint) {
        guard let model, model.presentation == .tile else { return }
        if panel.frame.contains(point) { return }
        if let statusFrame = statusItemFrameProvider?(),
           statusFrame.insetBy(dx: -6, dy: -6).contains(point) {
            return
        }
        hideTile()
    }
}
