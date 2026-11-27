import AppKit
import CoreAudio
import Foundation
import Observation

struct AudioOutputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32

    var iconName: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return "airpods"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeUSB:
            return "hifispeaker.fill"
        case kAudioDeviceTransportTypeBuiltIn:
            return name.localizedCaseInsensitiveContains("display") ? "display" : "laptopcomputer"
        default:
            return "speaker.wave.2.fill"
        }
    }
}

@MainActor
@Observable
final class AudioOutputManager {
    static let shared = AudioOutputManager()

    private(set) var devices: [AudioOutputDevice] = []
    private(set) var currentID: AudioDeviceID?
    @ObservationIgnored var onChange: (() -> Void)?

    private var listenersInstalled = false

    private init() {
        installListeners()
        refresh()
    }

    var currentDevice: AudioOutputDevice? {
        devices.first { $0.id == currentID }
    }

    func refresh() {
        let previous = currentID
        currentID = Self.readDefaultOutput()
        devices = Self.readOutputDevices()
        if currentID == nil {
            currentID = devices.first?.id
        }
        if previous != currentID {
            Log.info("Audio output: \(currentDevice?.name ?? "unknown")")
            onChange?()
        }
    }

    func setDefault(_ device: AudioOutputDevice) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = device.id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            size,
            &deviceID
        )
        if status != noErr {
            Log.error("Could not switch audio output to \(device.name): \(status)")
        } else {
            Log.info("Switched audio output to \(device.name)")
        }
        refresh()
    }

    func openSoundSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    func showMenu() {
        let menu = NSMenu()
        for device in devices {
            let item = ClosureMenuItem(title: device.name) { [weak self] in
                self?.setDefault(device)
            }
            item.state = device.id == currentID ? .on : .off
            menu.addItem(item)
        }
        if devices.isEmpty {
            menu.addItem(NSMenuItem(title: "Нет устройств вывода", action: nil, keyEquivalent: ""))
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Настройки звука…") { [weak self] in
            self?.openSoundSettings()
        })
        guard let event = NSApp.currentEvent,
              let view = PlayerWindowController.shared.panel.contentView else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    private func installListeners() {
        guard !listenersInstalled else { return }
        listenersInstalled = true

        let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        var defaultAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultAddress,
            DispatchQueue.main,
            defaultBlock
        )

        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        var devicesAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &devicesAddress,
            DispatchQueue.main,
            devicesBlock
        )
    }

    private static func readDefaultOutput() -> AudioDeviceID? {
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

    private static func readOutputDevices() -> [AudioOutputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }

        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }

        var result: [AudioOutputDevice] = []
        for id in ids {
            guard hasOutputChannels(id) else { continue }
            let name = readString(id, selector: kAudioObjectPropertyName) ?? ""
            guard !name.isEmpty, !name.contains("MiniPlayer EQ") else { continue }
            let uid = readString(id, selector: kAudioDevicePropertyDeviceUID) ?? String(id)
            guard !uid.hasPrefix("com.alexpog.miniplayer.tap") else { continue }
            let transport = readUInt32(id, selector: kAudioDevicePropertyTransportType) ?? 0
            result.append(AudioOutputDevice(id: id, uid: uid, name: name, transport: transport))
        }
        result.sort { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return result
    }

    private static func hasOutputChannels(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return false }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) } > 0
    }

    private static func readString(_ device: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        guard status == noErr else { return nil }
        let string = value as String
        return string.isEmpty ? nil : string
    }

    private static func readUInt32(_ device: AudioDeviceID, selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }
}
