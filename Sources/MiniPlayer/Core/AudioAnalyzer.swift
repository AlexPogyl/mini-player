import Accelerate
import AppKit
import CoreAudio
import Foundation
import Observation

@MainActor
@Observable
final class AudioAnalyzer {
    enum Status: String {
        case off
        case starting
        case running
        case denied
        case failed
    }

    private(set) var status: Status = .off
    private(set) var errorMessage: String?
    private(set) var levels: [CGFloat] = [0, 0, 0, 0, 0]

    @ObservationIgnored var onLevels: (([CGFloat]) -> Void)?
    @ObservationIgnored var onStatusChange: (() -> Void)?

    private let engine = AudioTapEngine()
    private var deviceUID: String?
    private var generation = 0
    private var suspended = false

    func update(enabled: Bool, deviceUID: String?) {
        guard enabled, let deviceUID else {
            stop()
            return
        }
        guard !suspended else { return }
        guard !(status == .running && self.deviceUID == deviceUID) else { return }
        guard !(status == .starting && self.deviceUID == deviceUID) else { return }

        stop()
        start(deviceUID: deviceUID)
    }

    func retry() {
        suspended = false
        status = .off
        errorMessage = nil
        onStatusChange?()
    }

    func stop() {
        generation += 1
        deviceUID = nil
        engine.stop()
        if status != .off || !levels.allSatisfy({ $0 == 0 }) {
            levels = [0, 0, 0, 0, 0]
            onLevels?(levels)
            status = .off
            errorMessage = nil
            onStatusChange?()
        }
    }

    private func start(deviceUID: String) {
        generation += 1
        let generation = generation
        self.deviceUID = deviceUID
        status = .starting
        errorMessage = nil
        onStatusChange?()

        engine.start(deviceUID: deviceUID) { [weak self] levels in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.levels = levels
                self.onLevels?(levels)
            }
        } completion: { [weak self] result in
            guard let self, self.generation == generation else { return }
            switch result {
            case .success:
                self.status = .running
                self.errorMessage = nil
                Log.info("Audio tap running for \(deviceUID)")
                self.onStatusChange?()
            case .failure(let error):
                self.status = .failed
                self.errorMessage = error.message
                self.suspended = true
                self.deviceUID = nil
                Log.error("Audio tap: \(error.message)")
                self.onStatusChange?()
            }
        }
    }
}

private enum AudioTapError: Error {
    case tap(OSStatus)
    case aggregate(OSStatus)
    case io(OSStatus)
    case start(OSStatus)

    var message: String {
        switch self {
        case .tap(let status):
            return "Нет доступа к системному аудио (\(status))."
        case .aggregate(let status):
            return "Не удалось создать аудиоустройство анализатора (\(status))."
        case .io(let status):
            return "Не удалось запустить аудиоанализатор (\(status))."
        case .start(let status):
            return "Не удалось запустить аудиоанализатор (\(status))."
        }
    }
}

/// Owns the Core Audio tap / aggregate / IOProc. All potentially slow CoreAudio
/// calls run on a private serial queue so the menu bar and settings window stay
/// responsive (creating an aggregate device can take seconds on some systems).
private final class AudioTapEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.alexpog.miniplayer.audio.engine", qos: .userInitiated)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var spectrum: AudioSpectrum?

    func start(
        deviceUID: String,
        onLevels: @escaping ([CGFloat]) -> Void,
        completion: @escaping (Result<Void, AudioTapError>) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.teardown()
            let result = self.createTap(deviceUID: deviceUID, onLevels: onLevels)
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.teardown()
        }
    }

    private func createTap(
        deviceUID: String,
        onLevels: @escaping ([CGFloat]) -> Void
    ) -> Result<Void, AudioTapError> {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "MiniPlayer EQ"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var tap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &tap)
        guard tapStatus == noErr, tap != kAudioObjectUnknown else {
            return .failure(.tap(tapStatus))
        }
        tapID = tap

        var format = Self.readTapFormat(tap)
        if format.mSampleRate <= 0 {
            format.mSampleRate = 48_000
        }

        let aggregateUID = "com.alexpog.miniplayer.tap.\(UUID().uuidString)"
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MiniPlayer EQ",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: deviceUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: description.uuid.uuidString
                ]
            ]
        ]

        var aggregate = AudioObjectID(kAudioObjectUnknown)
        let aggregateStatus = AudioHardwareCreateAggregateDevice(
            aggregateDescription as CFDictionary,
            &aggregate
        )
        guard aggregateStatus == noErr, aggregate != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(tap)
            tapID = AudioObjectID(kAudioObjectUnknown)
            return .failure(.aggregate(aggregateStatus))
        }
        aggregateID = aggregate

        let analyzer = AudioSpectrum(
            sampleRate: format.mSampleRate,
            fftSize: 2048,
            onLevels: onLevels
        )
        spectrum = analyzer

        var proc: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &proc,
            aggregate,
            DispatchQueue(label: "com.alexpog.miniplayer.audio.io", qos: .userInteractive)
        ) { _, inputData, _, _, _ in
            analyzer.process(inputData)
        }
        guard ioStatus == noErr, let proc else {
            teardown()
            return .failure(.io(ioStatus))
        }
        procID = proc

        let startStatus = AudioDeviceStart(aggregate, proc)
        guard startStatus == noErr else {
            teardown()
            return .failure(.start(startStatus))
        }

        Log.info("Audio tap engine started, \(Int(format.mSampleRate)) Hz")
        return .success(())
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        spectrum = nil
    }

    private static func readTapFormat(_ tapID: AudioObjectID) -> AudioStreamBasicDescription {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format)
        if status != noErr {
            Log.error("Could not read tap format: \(status)")
        }
        return format
    }
}

/// FFT-based spectrum analyzer. Runs on the audio I/O queue and publishes five
/// smoothed band levels (bass → treble) to the UI.
private final class AudioSpectrum: @unchecked Sendable {
    private let sampleRate: Double
    private let fftSize: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private var window: [Float]
    private let onLevels: ([CGFloat]) -> Void

    private var ring: [Float]
    private var writeIndex = 0
    private var real: [Float]
    private var imaginary: [Float]
    private var magnitudes: [Float]
    private var input: [Float]
    private var smoothed = [Float](repeating: 0, count: 5)
    private var lastAnalysis: CFAbsoluteTime = 0

    private let bands: [(low: Float, high: Float)] = [
        (20, 120),
        (120, 400),
        (400, 1_500),
        (1_500, 5_000),
        (5_000, 16_000)
    ]

    init(sampleRate: Double, fftSize: Int, onLevels: @escaping ([CGFloat]) -> Void) {
        self.sampleRate = max(sampleRate, 8_000)
        self.fftSize = fftSize
        self.log2n = vDSP_Length(log2(Double(fftSize)))
        self.setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        self.onLevels = onLevels
        self.ring = [Float](repeating: 0, count: fftSize)
        self.real = [Float](repeating: 0, count: fftSize / 2)
        self.imaginary = [Float](repeating: 0, count: fftSize / 2)
        self.magnitudes = [Float](repeating: 0, count: fftSize / 2)
        self.input = [Float](repeating: 0, count: fftSize)
        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        self.window = window
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    func process(_ bufferList: UnsafePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
        guard !list.isEmpty else { return }

        var frameCount = Int.max
        for buffer in list {
            guard let data = buffer.mData else { continue }
            let channels = max(Int(buffer.mNumberChannels), 1)
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels)
            frameCount = min(frameCount, frames)
        }
        guard frameCount != Int.max, frameCount > 0 else { return }
        frameCount = min(frameCount, 4096)

        for frame in 0..<frameCount {
            var sum: Float = 0
            var channelCount: Float = 0
            for buffer in list {
                guard let data = buffer.mData else { continue }
                let samples = data.assumingMemoryBound(to: Float.self)
                let channels = max(Int(buffer.mNumberChannels), 1)
                if channels == 1 {
                    sum += samples[frame]
                    channelCount += 1
                } else {
                    for channel in 0..<channels {
                        sum += samples[frame * channels + channel]
                        channelCount += 1
                    }
                }
            }
            guard channelCount > 0 else { continue }
            ring[writeIndex] = sum / channelCount
            writeIndex = (writeIndex + 1) % fftSize
        }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastAnalysis > 1.0 / 30.0 else { return }
        lastAnalysis = now
        analyze()
    }

    private func analyze() {
        for index in 0..<fftSize {
            input[index] = ring[(writeIndex + index) % fftSize]
        }
        vDSP_vmul(input, 1, window, 1, &input, 1, vDSP_Length(fftSize))

        real.withUnsafeMutableBufferPointer { realBuffer in
            imaginary.withUnsafeMutableBufferPointer { imagBuffer in
                var split = DSPSplitComplex(
                    realp: realBuffer.baseAddress!,
                    imagp: imagBuffer.baseAddress!
                )
                input.withUnsafeBufferPointer { inputBuffer in
                    inputBuffer.baseAddress!.withMemoryRebound(
                        to: DSPComplex.self,
                        capacity: fftSize / 2
                    ) { complexPointer in
                        vDSP_ctoz(complexPointer, 2, &split, 1, vDSP_Length(fftSize / 2))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                magnitudes.withUnsafeMutableBufferPointer { magnitudeBuffer in
                    vDSP_zvmags(&split, 1, magnitudeBuffer.baseAddress!, 1, vDSP_Length(fftSize / 2))
                }
            }
        }

        let binWidth = sampleRate / Double(fftSize)
        var result = [CGFloat](repeating: 0, count: 5)
        for (index, band) in bands.enumerated() {
            let low = max(1, Int(floor(Double(band.low) / binWidth)))
            let high = min(fftSize / 2 - 1, Int(ceil(Double(band.high) / binWidth)))
            guard high >= low else { continue }
            var sum: Float = 0
            for bin in low...high {
                sum += magnitudes[bin]
            }
            let scale = 1.0 / Float(fftSize / 2)
            let rms = sqrt(sum / Float(high - low + 1)) * scale
            let decibels = 20 * log10(max(rms, 1e-7))
            let normalized = max(0, min(1, (decibels + 54) / 54))
            let boosted = pow(normalized, 0.78)
            let current = smoothed[index] * 0.76
            smoothed[index] = max(Float(boosted), current)
            result[index] = CGFloat(smoothed[index])
        }
        onLevels(result)
    }
}
