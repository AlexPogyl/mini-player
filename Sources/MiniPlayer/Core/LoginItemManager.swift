import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class LoginItemManager {
    static let shared = LoginItemManager()

    private(set) var isEnabled = false
    private(set) var requiresApproval = false
    private(set) var lastError: String?

    private let agentLabel = "com.alexpog.miniplayer.login"
    private var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    private init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        let agentExists = FileManager.default.fileExists(atPath: agentURL.path)
        isEnabled = status == .enabled || agentExists
        requiresApproval = status == .requiresApproval && !agentExists
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        lastError = nil
        if enabled {
            removeAgent()
            do {
                try SMAppService.mainApp.register()
            } catch {
                Log.error("SMAppService register failed: \(error)")
            }
            refresh()
            if SMAppService.mainApp.status == .enabled {
                Log.info("Login item enabled via SMAppService")
                return true
            }

            // A locally built, ad-hoc signed app is not always accepted by
            // SMAppService. A per-user LaunchAgent is an equivalent fallback
            // that works without special entitlements or admin rights.
            if installAgent() {
                refresh()
                Log.info("Login item enabled via LaunchAgent fallback")
                return true
            }
            lastError = "Не удалось включить автозапуск."
            refresh()
            return false
        } else {
            do {
                try SMAppService.mainApp.unregister()
            } catch {
                Log.error("SMAppService unregister failed: \(error)")
            }
            removeAgent()
            refresh()
            Log.info("Login item disabled")
            return !isEnabled
        }
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func installAgent() -> Bool {
        let appPath = Bundle.main.bundlePath
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appPath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive"
        ]
        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            )
            try FileManager.default.createDirectory(
                at: agentURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: agentURL, options: .atomic)
            Log.info("Wrote LaunchAgent at \(agentURL.path)")
            return true
        } catch {
            Log.error("Could not write LaunchAgent: \(error)")
            return false
        }
    }

    private func removeAgent() {
        guard FileManager.default.fileExists(atPath: agentURL.path) else { return }
        try? FileManager.default.removeItem(at: agentURL)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())/\(agentLabel)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
        Log.info("Removed LaunchAgent")
    }
}
