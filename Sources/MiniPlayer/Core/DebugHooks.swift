import Darwin
import AppKit
import Foundation

/// Hidden test hooks used while developing the UI. They are harmless in normal
/// use and let the app be driven without accessibility permissions.
@MainActor
final class DebugHooks {
    private let model: PlayerModel
    private let onShowSettings: () -> Void
    private let center = DistributedNotificationCenter.default()
    private var tokens: [NSObjectProtocol] = []
    private let commandQueue = DispatchQueue(label: "com.alexpog.miniplayer.debug.fifo")
    private let fifoPath = "/tmp/miniplayer.fifo"

    init(model: PlayerModel, settings: Settings, onShowSettings: @escaping () -> Void) {
        self.model = model
        self.onShowSettings = onShowSettings

        observe("com.alexpog.miniplayer.debug.show-tile") {
            PlayerWindowController.shared.showTile()
        }
        observe("com.alexpog.miniplayer.debug.show-pill") {
            PlayerWindowController.shared.showPill()
        }
        observe("com.alexpog.miniplayer.debug.hide") {
            PlayerWindowController.shared.hideTileImmediately()
            PlayerWindowController.shared.hidePillImmediately()
        }
        observe("com.alexpog.miniplayer.debug.hide-pill") {
            PlayerWindowController.shared.hidePillToMenuBar()
        }
        observe("com.alexpog.miniplayer.debug.settings") {
            self.onShowSettings()
        }
        observe("com.alexpog.miniplayer.debug.hover-on") {
            self.model.isPillHovered = true
        }
        observe("com.alexpog.miniplayer.debug.hover-off") {
            self.model.isPillHovered = false
        }
        observe("com.alexpog.miniplayer.debug.demo-lyrics") {
            self.model.debugInjectLyrics()
        }
        observe("com.alexpog.miniplayer.debug.demo-off") {
            self.model.debugClearInjectedLyrics()
        }
        observe("com.alexpog.miniplayer.debug.quit") {
            NSApp.terminate(nil)
        }

        startCommandPipe()
    }

    private func startCommandPipe() {
        unlink(fifoPath)
        guard mkfifo(fifoPath, 0o600) == 0 else {
            Log.error("Could not create debug FIFO")
            return
        }
        commandQueue.async { [weak self] in
            guard let self else { return }
            while true {
                let descriptor = open(self.fifoPath, O_RDONLY)
                guard descriptor >= 0 else { return }
                let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                while let data = try? handle.read(upToCount: 256), !data.isEmpty {
                    guard let text = String(data: data, encoding: .utf8) else { continue }
                    for line in text.split(separator: "\n") {
                        let command = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !command.isEmpty {
                            DispatchQueue.main.async {
                                self.perform(command)
                            }
                        }
                    }
                }
            }
        }
    }

    private func perform(_ command: String) {
        Log.info("Debug command: \(command)")
        switch command {
        case "tile":
            PlayerWindowController.shared.showTile()
        case "pill":
            PlayerWindowController.shared.showPill()
        case "pause":
            model.togglePlayPause()
        case "hover":
            model.isPillHovered = true
        case "unhover":
            model.isPillHovered = false
        case "settings":
            onShowSettings()
        case "demo":
            model.debugInstallDemoTrack()
        case "undemo":
            model.debugClearInjectedLyrics()
        case "hide":
            PlayerWindowController.shared.hideTileImmediately()
            PlayerWindowController.shared.hidePillImmediately()
        case "dump":
            Log.info("DUMP track=\(model.track?.title ?? "nil") playing=\(model.isPlaying) presentation=\(String(describing: model.presentation)) lyrics=\(model.lyricLines.count) index=\(String(describing: model.lyricIndex)) frame=\(NSStringFromRect(PlayerWindowController.shared.panel.frame))")
        case "status":
            StatusItemController.current?.logState()
        case "red":
            StatusItemController.current?.setDebugFill(true)
        case "nored":
            StatusItemController.current?.setDebugFill(false)
        case "login-on":
            let ok = LoginItemManager.shared.setEnabled(true)
            Log.info("Login item enable result=\(ok) status=\(LoginItemManager.shared.isEnabled) error=\(LoginItemManager.shared.lastError ?? "nil")")
        case "login-off":
            let ok = LoginItemManager.shared.setEnabled(false)
            Log.info("Login item disable result=\(ok) status=\(LoginItemManager.shared.isEnabled)")
        case "login-status":
            LoginItemManager.shared.refresh()
            Log.info("Login item status=\(LoginItemManager.shared.isEnabled) approval=\(LoginItemManager.shared.requiresApproval)")
        case "quit":
            NSApp.terminate(nil)
        default:
            Log.info("Unknown debug command: \(command)")
        }
    }

    private func observe(_ name: String, handler: @escaping () -> Void) {
        let token = center.addObserver(
            forName: Notification.Name(name),
            object: nil,
            queue: .main
        ) { _ in
            Log.info("Debug notification: \(name)")
            handler()
        }
        tokens.append(token)
    }
}
