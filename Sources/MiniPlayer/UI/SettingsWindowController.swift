import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private var hasCentered = false

    init(
        model: PlayerModel,
        settings: Settings,
        volume: SystemVolume,
        login: LoginItemManager,
        runtime: RuntimeStatus,
        analyzer: AudioAnalyzer,
        onRestartConnection: @escaping () -> Void,
        onRetryAudioTap: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Mini Player"
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.backgroundColor = NSColor(calibratedRed: 0.055, green: 0.06, blue: 0.075, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.moveToActiveSpace]
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.setContentSize(NSSize(width: 580, height: 720))

        let root = SettingsView(
            model: model,
            settings: settings,
            volume: volume,
            login: login,
            runtime: runtime,
            analyzer: analyzer,
            onRestartConnection: onRestartConnection,
            onRetryAudioTap: onRetryAudioTap,
            onQuit: onQuit
        )
        let hosting = FirstMouseHostingView(rootView: root)
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = NSRect(x: 0, y: 0, width: 580, height: 720)
        window.contentView = hosting

        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        guard let window else { return }
        if !hasCentered {
            window.center()
            hasCentered = true
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // The app keeps running in the menu bar after settings are closed.
    }
}
