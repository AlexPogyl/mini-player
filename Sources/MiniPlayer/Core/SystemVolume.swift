import CoreAudio
import Foundation
import Observation

@MainActor
@Observable
final class SystemVolume {
    var value: Float = 0.5
    private(set) var isAvailable = false

    private var deviceID: AudioDeviceID?

    init() {
        refresh()
    }

    func refresh() {
        guard let device = defaultOutputDevice() else {
            isAvailable = false
            return
        }
        deviceID = device
        if let volume = readVolume(device: device) {
            value = volume
            isAvailable = true
        } else {
            isAvailable = false
        }
    }

    func set(_ newValue: Float) {
        let clamped = min(max(newValue, 0), 1)
        value = clamped
        guard let device = deviceID ?? defaultOutputDevice() else { return }
        deviceID = device
        if !writeVolume(device: device, value: clamped) {
            isAvailable = false
        }
    }

    private func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &device
        )
        return status == noErr && device != 0 ? device : nil
    }

    private func readVolume(device: AudioDeviceID) -> Float? {
        if let value = readVolume(device: device, element: kAudioObjectPropertyElementMain) {
            return value
        }
        let left = readVolume(device: device, element: 1)
        let right = readVolume(device: device, element: 2)
        if let left, let right { return (left + right) / 2 }
        return left ?? right
    }

    private func readVolume(device: AudioDeviceID, element: UInt32) -> Float? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        guard status == noErr else { return nil }
        return value
    }

    private func writeVolume(device: AudioDeviceID, value: Float) -> Bool {
        if writeVolume(device: device, element: kAudioObjectPropertyElementMain, value: value) {
            return true
        }
        let left = writeVolume(device: device, element: 1, value: value)
        let right = writeVolume(device: device, element: 2, value: value)
        return left || right
    }

    private func writeVolume(device: AudioDeviceID, element: UInt32, value: Float) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else {
            return false
        }
        var scalar = Float32(value)
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &scalar) == noErr
    }
}
