import Foundation
import os

enum AppPaths {
    static let bundleID = "com.alexpog.miniplayer"

    static var resources: URL {
        Bundle.main.resourceURL ?? Bundle.main.bundleURL
    }

    static var adapterScript: URL {
        resources.appendingPathComponent("mediaremote-adapter.pl")
    }

    static var adapterFramework: URL {
        resources.appendingPathComponent("MediaRemoteAdapter.framework")
    }

    static var caches: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent(bundleID, isDirectory: true)
    }

    static var lyricsCache: URL {
        caches.appendingPathComponent("lyrics", isDirectory: true)
    }

    static var logs: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Logs", isDirectory: true)
    }

    static func ensureDirectories() {
        for url in [caches, lyricsCache, logs] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

enum Log {
    private static let queue = DispatchQueue(label: "com.alexpog.miniplayer.log")
    private static let logger = Logger(subsystem: AppPaths.bundleID, category: "app")
    private static let fileURL = AppPaths.logs.appendingPathComponent("MiniPlayer.log")

    static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        append("INFO", message)
    }

    static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        append("ERROR", message)
    }

    private static func append(_ level: String, _ message: String) {
        queue.async {
            let stamp = ISO8601DateFormatter().string(from: Date())
            let line = "\(stamp) [\(level)] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: fileURL)
            }
        }
    }

    static func trimIfNeeded() {
        queue.async {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                  let size = attrs[.size] as? Int, size > 512 * 1024 else { return }
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
