import AppKit
import Foundation
import ImageIO

struct NowPlayingSnapshot {
    var isEmpty = false
    var title: String?
    var artist: String?
    var album: String?
    var duration: TimeInterval = 0
    var elapsed: TimeInterval = 0
    var timestamp: Date = Date()
    var isPlaying = false
    var playbackRate: Double = 0
    var artwork: NSImage?
    var backdrop: NSImage?
    var artworkID: String?
    var bundleIdentifier: String?
    var parentBundleIdentifier: String?
    var processIdentifier: pid_t?
    var contentIdentifier: String?
    var supportsNext = true
    var supportsPrevious = true
    var supportsSeek = true
}

enum MediaCommand {
    case togglePlayPause
    case next
    case previous
    case seek(TimeInterval)
}

/// Loads MediaRemote inside Apple's own entitled `/usr/bin/perl` process.
/// Reading now-playing data from a third-party process directly has been gated
/// since macOS 15.4; sending commands still works and is used directly below.
final class NowPlayingService {
    private let parseQueue = DispatchQueue(label: "com.alexpog.miniplayer.nowplaying.parse", qos: .userInitiated)
    private let commandQueue = DispatchQueue(label: "com.alexpog.miniplayer.nowplaying.commands", qos: .userInitiated)

    private var process: Process?
    private var outputPipe: Pipe?
    private var inputPipe: Pipe?
    private var buffer = Data()
    private var merged: [String: Any] = [:]
    private var stopping = false
    private var restartScheduled = false
    private var clearWorkItem: DispatchWorkItem?
    private var eventCount = 0

    private var cachedArtworkBase64: String?
    private var cachedArtwork: NSImage?
    private var cachedBackdrop: NSImage?

    var onUpdate: ((NowPlayingSnapshot) -> Void)?
    var onAvailabilityChange: ((Bool) -> Void)?

    private let direct = MediaRemoteDirect()

    // MARK: - Lifecycle

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard process == nil else { return }
        stopping = false
        guard FileManager.default.fileExists(atPath: AppPaths.adapterScript.path),
              FileManager.default.fileExists(atPath: AppPaths.adapterFramework.path) else {
            Log.error("MediaRemote adapter resources are missing")
            onAvailabilityChange?(false)
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [
            AppPaths.adapterScript.path,
            AppPaths.adapterFramework.path,
            "stream", "--micros", "--debounce=80"
        ]
        process.environment = ProcessInfo.processInfo.environment

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        self.outputPipe = stdout

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self, !data.isEmpty else { return }
            self.parseQueue.async { self.consume(data) }
        }

        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let text = String(data: data, encoding: .utf8), !text.isEmpty {
                Log.error("adapter: \(text.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
        }

        process.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                self.outputPipe = nil
                self.onAvailabilityChange?(false)
                Log.error("MediaRemote stream exited with code \(proc.terminationStatus)")
                self.scheduleRestart()
            }
        }

        do {
            try process.run()
            self.process = process
            Log.info("MediaRemote stream started (pid \(process.processIdentifier))")
            onAvailabilityChange?(true)
        } catch {
            Log.error("Could not start MediaRemote stream: \(error)")
            self.process = nil
            onAvailabilityChange?(false)
            scheduleRestart()
        }
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        stopping = true
        clearWorkItem?.cancel()
        clearWorkItem = nil
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        process?.terminationHandler = nil
        if process?.isRunning == true {
            process?.terminate()
        }
        process = nil
        outputPipe = nil
    }

    private func scheduleRestart() {
        guard !stopping, !restartScheduled else { return }
        restartScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.restartScheduled = false
            guard !self.stopping, self.process == nil else { return }
            Log.info("Restarting MediaRemote stream")
            self.start()
        }
    }

    // MARK: - Parsing

    private func consume(_ data: Data) {
        buffer.append(data)
        let newline = Data([0x0A])
        while let range = buffer.firstRange(of: newline) {
            let line = buffer.subdata(in: 0..<range.lowerBound)
            buffer.removeSubrange(0..<range.upperBound)
            guard !line.isEmpty else { continue }
            handleLine(line)
        }
        if buffer.count > 4 * 1024 * 1024 {
            buffer.removeAll(keepingCapacity: true)
        }
    }

    private func handleLine(_ line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              (object["type"] as? String) == "data",
              let payload = object["payload"] as? [String: Any] else {
            return
        }

        let isDiff = object["diff"] as? Bool ?? false
        if isDiff {
            for (key, value) in payload {
                if value is NSNull {
                    merged.removeValue(forKey: key)
                } else {
                    merged[key] = value
                }
            }
        } else {
            merged = payload
        }

        let hasIdentity = merged["title"] != nil || merged["playing"] != nil
        if hasIdentity {
            clearWorkItem?.cancel()
            clearWorkItem = nil
            eventCount += 1
            emitSnapshot()
            if eventCount >= 5000 {
                // Recycle the long-lived perl process occasionally; the next
                // process sends a fresh full snapshot, so nothing is lost.
                eventCount = 0
                DispatchQueue.main.async { [weak self] in
                    self?.restartStream()
                }
            }
        } else {
            scheduleClearIfNeeded()
        }
    }

    private func scheduleClearIfNeeded() {
        guard clearWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.clearWorkItem = nil
            self.merged.removeAll()
            let snapshot = NowPlayingSnapshot(isEmpty: true)
            DispatchQueue.main.async { self.onUpdate?(snapshot) }
        }
        clearWorkItem = item
        parseQueue.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    private func restartStream() {
        guard !stopping else { return }
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        outputPipe = nil
        start()
    }

    private func emitSnapshot() {
        let title = (merged["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let title, !title.isEmpty else { return }

        let artist = merged["artist"] as? String
        let album = merged["album"] as? String
        let playing = (merged["playing"] as? Bool) ?? false
        let rate = (merged["playbackRate"] as? NSNumber)?.doubleValue ?? (playing ? 1 : 0)
        let duration = ((merged["durationMicros"] as? NSNumber)?.doubleValue ?? 0) / 1_000_000
        let elapsed = ((merged["elapsedTimeMicros"] as? NSNumber)?.doubleValue ?? 0) / 1_000_000
        let timestampMicros = (merged["timestampEpochMicros"] as? NSNumber)?.doubleValue ?? 0
        let timestamp = timestampMicros > 0
            ? Date(timeIntervalSince1970: timestampMicros / 1_000_000)
            : Date()
        let bundleID = merged["bundleIdentifier"] as? String
        let parentBundleID = merged["parentApplicationBundleIdentifier"] as? String
        let pidNumber = (merged["processIdentifier"] as? NSNumber)?.int32Value
        let contentID = merged["contentItemIdentifier"] as? String

        var supportsNext = true
        var supportsPrevious = true
        var supportsSeek = true
        if let commands = merged["supportedCommands"] as? [[String: Any]] {
            var hasNext = false
            var hasPrevious = false
            var hasSeek = false
            for command in commands {
                guard let identifier = (command["id"] as? NSNumber)?.intValue else { continue }
                let enabled = (command["enabled"] as? Bool) ?? true
                if identifier == 4, enabled { hasNext = true }
                if identifier == 5, enabled { hasPrevious = true }
                if identifier == 24, enabled { hasSeek = true }
            }
            supportsNext = hasNext
            supportsPrevious = hasPrevious
            supportsSeek = hasSeek
        }

        var artwork: NSImage?
        var backdrop: NSImage?
        var artworkID: String?
        if let base64 = merged["artworkData"] as? String, !base64.isEmpty {
            artworkID = String(base64.hashValue)
            if base64 != cachedArtworkBase64 {
                if let data = Data(base64Encoded: base64), let images = Self.decodeArtwork(data) {
                    cachedArtworkBase64 = base64
                    cachedArtwork = images.large
                    cachedBackdrop = images.small
                }
            }
            // Only hand the images over when they changed; the view model
            // keeps them otherwise. The first snapshot always carries them.
            if base64 == cachedArtworkBase64 {
                artwork = cachedArtwork
                backdrop = cachedBackdrop
            }
        }

        let snapshot = NowPlayingSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed,
            timestamp: timestamp,
            isPlaying: playing && rate > 0.01,
            playbackRate: rate,
            artwork: artwork,
            backdrop: backdrop,
            artworkID: artworkID,
            bundleIdentifier: bundleID,
            parentBundleIdentifier: parentBundleID,
            processIdentifier: pidNumber.map { pid_t($0) },
            contentIdentifier: contentID,
            supportsNext: supportsNext,
            supportsPrevious: supportsPrevious,
            supportsSeek: supportsSeek
        )
        DispatchQueue.main.async { self.onUpdate?(snapshot) }
    }

    private static func decodeArtwork(_ data: Data) -> (large: NSImage, small: NSImage)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        func thumbnail(_ maxPixel: Int) -> NSImage? {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        guard let large = thumbnail(900), let small = thumbnail(96) else { return nil }
        return (large, small)
    }

    // MARK: - Commands

    func send(_ command: MediaCommand) {
        switch command {
        case .togglePlayPause:
            if direct.send(2) { return }
            runAdapter(["send", "2"])
        case .next:
            if direct.send(4) { return }
            runAdapter(["send", "4"])
        case .previous:
            if direct.send(5) { return }
            runAdapter(["send", "5"])
        case .seek(let time):
            let clamped = max(0, time)
            direct.setElapsed(clamped)
            // The private setter is not validated by MediaRemote; the adapter
            // path is the reliable fallback if the direct call is unavailable.
            if !direct.canSetElapsed {
                runAdapter(["seek", String(Int64(clamped * 1_000_000))])
            }
        }
    }

    private func runAdapter(_ arguments: [String]) {
        commandQueue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = [AppPaths.adapterScript.path, AppPaths.adapterFramework.path] + arguments
            process.environment = ProcessInfo.processInfo.environment
            let stderr = Pipe()
            process.standardError = stderr
            process.standardOutput = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    let data = stderr.fileHandleForReading.readDataToEndOfFile()
                    let text = String(data: data, encoding: .utf8) ?? ""
                    Log.error("adapter command \(arguments) failed: \(text)")
                }
            } catch {
                Log.error("adapter command failed to launch: \(error)")
            }
        }
    }
}

// MARK: - Direct control

private final class MediaRemoteDirect {
    private var handle: UnsafeMutableRawPointer?
    private var sendFunction: (@convention(c) (Int32, CFDictionary?) -> Bool)?
    private var setElapsedFunction: (@convention(c) (Double) -> Void)?

    var canSetElapsed: Bool { setElapsedFunction != nil }

    init() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        handle = dlopen(path, RTLD_LAZY)
        guard let handle else {
            Log.error("Could not open MediaRemote for commands")
            return
        }
        if let symbol = dlsym(handle, "MRMediaRemoteSendCommand") {
            sendFunction = unsafeBitCast(symbol, to: (@convention(c) (Int32, CFDictionary?) -> Bool).self)
        }
        if let symbol = dlsym(handle, "MRMediaRemoteSetElapsedTime") {
            setElapsedFunction = unsafeBitCast(symbol, to: (@convention(c) (Double) -> Void).self)
        }
    }

    func send(_ command: Int32) -> Bool {
        sendFunction?(command, nil) ?? false
    }

    func setElapsed(_ seconds: Double) {
        setElapsedFunction?(seconds)
    }
}
