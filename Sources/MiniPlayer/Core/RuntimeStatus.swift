import Foundation
import Observation

@MainActor
@Observable
final class RuntimeStatus {
    var adapterAvailable = false
    var lastEventAt: Date?
    var restartCount = 0
    var lastError: String?

    var statusText: String {
        if adapterAvailable {
            if let lastEventAt {
                let seconds = Int(Date().timeIntervalSince(lastEventAt))
                if seconds < 5 { return "Подключено, медиа активно" }
                return "Подключено, ожидание аудио"
            }
            return "Подключено к системному плееру"
        }
        return "Нет подключения к MediaRemote"
    }
}
