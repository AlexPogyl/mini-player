import AppKit

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        target = self
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func fire() {
        handler()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings.shared
    private let runtime = RuntimeStatus()
    private let volume = SystemVolume()
    private let audioOutput = AudioOutputManager.shared
    private let audioAnalyzer = AudioAnalyzer()
    private let login = LoginItemManager.shared

    private var model: PlayerModel!
    private var nowPlaying: NowPlayingService!
    private var statusItem: StatusItemController!
    private var settingsWindow: SettingsWindowController?
    private var debugHooks: DebugHooks?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppPaths.ensureDirectories()
        NSApp.setActivationPolicy(.accessory)

        model = PlayerModel(settings: settings)
        nowPlaying = NowPlayingService()
        statusItem = StatusItemController(settings: settings)

        PlayerWindowController.shared.configure(model: model, settings: settings, volume: volume, audioOutput: audioOutput)
        PlayerWindowController.shared.statusItemFrameProvider = { [weak self] in
            self?.statusItem.screenFrame()
        }
        PlayerWindowController.shared.onOpenSettings = { [weak self] in
            self?.showSettings()
        }

        statusItem.onClick = {
            PlayerWindowController.shared.toggleTile()
        }
        statusItem.menuProvider = { [weak self] in
            self?.buildMenu() ?? NSMenu()
        }

        audioAnalyzer.onLevels = { [weak self] levels in
            self?.statusItem.setReactiveLevels(levels)
        }
        audioAnalyzer.onStatusChange = { [weak self] in
            guard let self else { return }
            if self.audioAnalyzer.status != .running {
                self.statusItem.setReactiveLevels(nil)
            }
            Log.info("Audio analyzer: \(self.audioAnalyzer.status.rawValue) \(self.audioAnalyzer.errorMessage ?? "")")
        }
        audioOutput.onChange = { [weak self] in
            self?.updateAudioAnalyzer()
        }

        model.onCommand = { [weak self] command in
            self?.nowPlaying.send(command)
        }
        model.onSessionChanged = { [weak self] in
            self?.refreshStatusItem()
        }
        model.onSessionEnded = {
            PlayerWindowController.shared.hideForSessionEnd()
        }
        model.onTrackChanged = { [weak self] in
            guard let self else { return }
            if self.settings.showArtworkTile || self.settings.showArtworkPill {
                // A new cover can change the backdrop; the views observe it.
            }
            self.refreshStatusItem()
        }

        nowPlaying.onUpdate = { [weak self] snapshot in
            guard let self else { return }
            self.runtime.lastEventAt = Date()
            self.model.apply(snapshot)
            self.refreshStatusItem()
        }
        nowPlaying.onAvailabilityChange = { [weak self] available in
            guard let self else { return }
            self.runtime.adapterAvailable = available
            if !available {
                Log.error("MediaRemote adapter unavailable")
            }
        }

        settings.onChange = { [weak self] in
            guard let self else { return }
            self.model.settingsDidChange()
            PlayerWindowController.shared.updateSize()
            self.refreshStatusItem()
            self.updateAudioAnalyzer()
        }

        nowPlaying.start()
        #if DEBUG
        debugHooks = DebugHooks(model: model, settings: settings, onShowSettings: { [weak self] in
            self?.showSettings()
        })
        #endif

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            if !self.settings.hasCompletedOnboarding {
                self.settings.hasCompletedOnboarding = true
                self.showSettings()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        audioAnalyzer.stop()
        nowPlaying?.stop()
        PlayerWindowController.shared.hideForSessionEnd()
    }

    private func refreshStatusItem() {
        statusItem.update(track: model.track, isPlaying: model.isPlaying, isInPauseGrace: model.isInPauseGrace)
        updateAudioAnalyzer()
    }

    private func updateAudioAnalyzer() {
        let shouldRun = settings.audioReactiveEQ && model.isPlaying && model.track != nil
        audioAnalyzer.update(enabled: shouldRun, deviceUID: audioOutput.currentDevice?.uid)
    }

    private func showSettings() {
        PlayerWindowController.shared.hideTileImmediately()
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                model: model,
                settings: settings,
                volume: volume,
                login: login,
                runtime: runtime,
                analyzer: audioAnalyzer,
                onRestartConnection: { [weak self] in
                    self?.restartConnection()
                },
                onRetryAudioTap: { [weak self] in
                    guard let self else { return }
                    self.audioAnalyzer.retry()
                    self.updateAudioAnalyzer()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        }
        settingsWindow?.show()
    }

    private func restartConnection() {
        nowPlaying.stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.nowPlaying.start()
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        if let track = model.track {
            let title = "\(track.title) — \(track.artist)"
            let item = ClosureMenuItem(title: title) {
                PlayerWindowController.shared.showTile()
            }
            item.image = track.appIcon
            menu.addItem(item)
            menu.addItem(.separator())
        }

        menu.addItem(ClosureMenuItem(title: "Открыть плеер") {
            PlayerWindowController.shared.showTile()
        })
        menu.addItem(ClosureMenuItem(title: "Плавающий плеер") {
            if self.model.presentation == .pill {
                PlayerWindowController.shared.hidePillToMenuBar()
            } else {
                PlayerWindowController.shared.showPill()
            }
        })

        let hideMiniItem = ClosureMenuItem(title: "Скрывать мини-плеер через 15 секунд") { [weak self] in
            self?.settings.hideMiniPlayerOnPause.toggle()
        }
        hideMiniItem.state = settings.hideMiniPlayerOnPause ? .on : .off
        hideMiniItem.isEnabled = settings.hideWhenPaused
        menu.addItem(hideMiniItem)

        menu.addItem(ClosureMenuItem(title: "Настройки…", keyEquivalent: ",") {
            self.showSettings()
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "О программе Mini Player") {
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Выход", keyEquivalent: "q") {
            NSApp.terminate(nil)
        })
        return menu
    }
}
