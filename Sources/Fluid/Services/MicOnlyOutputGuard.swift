import CoreAudio
import Foundation

/// Keeps the Mac's sound output off a microphone that has no speaker.
///
/// macOS moves the output to every Bluetooth audio device that connects. A DJI Mic transmitter
/// paired straight to the Mac speaks only HFP, the hands-free profile (the one classic Bluetooth
/// profile that carries a microphone), so it reports itself as a headset (Minor Type: Headset)
/// and macOS sends all sound, MouthKeys' own cues included, into a transmitter with no speaker.
/// When the output or the alert output lands on one, this puts it back on the last real output,
/// else the built-in speakers. Using the transmitter as a microphone is unaffected.
///
/// Reads and writes Core Audio on the HAL lane, never on main; does nothing under
/// `TestHostQuietMode`, so no test ever changes the Mac's output.
@MainActor
final class MicOnlyOutputGuard {
    static let shared = MicOnlyOutputGuard()

    private var listeners: [CoreAudioPropertyListener] = []
    /// The last output that was not a mic-only device, per selector.
    private var lastGoodOutputUID: [AudioObjectPropertySelector: String] = [:]

    private static let selectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioHardwarePropertyDefaultSystemOutputDevice,
    ]

    private var started = false

    func start() {
        guard TestHostQuietMode.isActive == false, self.started == false else { return }
        self.started = true
        self.installListeners()
        // A coreaudiod restart drops every listener on the old server.
        NotificationCenter.default.addObserver(forName: .coreAudioServiceDidRestart, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.installListeners() }
        }
    }

    private func installListeners() {
        self.listeners.forEach { $0.remove() }
        self.listeners.removeAll()
        let system = AudioObjectID(kAudioObjectSystemObject)
        for selector in Self.selectors {
            let address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let added = CoreAudioPropertyListener.add(objectID: system, address: address, queue: .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.check(selector) }
            }
            if let listener = added.listener { self.listeners.append(listener) }
            self.check(selector)
        }
    }

    /// A device that takes the output but has no speaker: a DJI Mic transmitter over Bluetooth.
    nonisolated static func isMicOnlyOutput(_ device: AudioDevice.Device) -> Bool {
        let bluetooth = device.transportType == kAudioDeviceTransportTypeBluetooth
            || device.transportType == kAudioDeviceTransportTypeBluetoothLE
        return bluetooth && SettingsStore.MicrophonePriorityEntry.isDJIMic(uid: device.uid, name: device.name)
    }

    /// Where to move the output off a mic-only device: the last real output if it is still
    /// there, else the built-in speakers, else nowhere (leave it).
    nonisolated static func restoreTarget(lastGoodUID: String?, outputs: [AudioDevice.Device]) -> AudioDevice.Device? {
        let candidates = outputs.filter { $0.hasOutput && Self.isMicOnlyOutput($0) == false }
        if let lastGoodUID, let lastGood = candidates.first(where: { $0.uid == lastGoodUID }) {
            return lastGood
        }
        return candidates.first { $0.transportType == kAudioDeviceTransportTypeBuiltIn }
    }

    private func check(_ selector: AudioObjectPropertySelector) {
        let lastGoodUID = self.lastGoodOutputUID[selector]
        CoreAudioHAL.background("mic_only_output_guard") { [weak self] in
            let isSystem = selector == kAudioHardwarePropertyDefaultSystemOutputDevice
            guard let current = isSystem ? AudioDevice.getDefaultSystemOutputDevice() : AudioDevice.getDefaultOutputDevice()
            else { return }
            guard Self.isMicOnlyOutput(current) else {
                DispatchQueue.main.async { self?.lastGoodOutputUID[selector] = current.uid }
                return
            }
            let outputs = AudioDevice.listOutputDevices()
            let label = isSystem ? "system_output" : "output"
            guard let target = Self.restoreTarget(lastGoodUID: lastGoodUID, outputs: outputs) else {
                DebugLogger.shared.warning(
                    "OUTPUT_GUARD \(label) on mic-only '\(current.name)', no other output to restore",
                    source: "MicOnlyOutputGuard"
                )
                return
            }
            let ok = isSystem
                ? AudioDevice.setDefaultSystemOutputDevice(uid: target.uid)
                : AudioDevice.setDefaultOutputDevice(uid: target.uid)
            DebugLogger.shared.info(
                "OUTPUT_GUARD \(label) moved from='\(current.name)' to='\(target.name)' ok=\(ok)",
                source: "MicOnlyOutputGuard"
            )
        }
    }
}
