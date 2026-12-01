import CoreAudio
import Foundation

/// Keeps the Mac's sound output off a microphone that has no speaker.
///
/// macOS moves the output to every Bluetooth audio device that connects. A DJI Mic transmitter
/// paired straight to the Mac speaks only HFP, the hands-free profile (the one classic Bluetooth
/// profile that carries a microphone), so it reports itself as a headset (Minor Type: Headset)
/// with a one-channel output, and macOS sends all sound, MouthKeys' own cues included, into a
/// transmitter with no speaker. When the output lands on one, this moves it back: the last real
/// output, else the output picked in Settings, else the built-in speakers, else any other output.
/// Using the transmitter as a microphone is unaffected.
///
/// The alert output follows the main output unless the user pinned it, so it is checked once,
/// shortly after the main output has moved, and set only if it is still on the transmitter:
/// setting it while it follows would pin it. A device moved away from three times in ten seconds
/// (an auto-switcher or a call app fighting back, or someone who wants it) is left alone until it
/// disconnects.
///
/// Core Audio runs on the HAL lane, never on main, and the guard's state lives there too. Does
/// nothing under `TestHostQuietMode`, so no test ever changes the Mac's output.
@MainActor
final class MicOnlyOutputGuard {
    static let shared = MicOnlyOutputGuard()

    nonisolated static let backoffMoves = 3
    nonisolated static let backoffWindow: TimeInterval = 10
    /// How long the alert output gets to follow the main output back before it is checked.
    nonisolated static let systemOutputSettle: TimeInterval = 0.25

    private var listeners: [CoreAudioPropertyListener] = []
    private var started = false
    private let state = State()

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
        let address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let added = CoreAudioPropertyListener.add(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            address: address,
            queue: .main
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.check() }
        }
        if let listener = added.listener { self.listeners.append(listener) }
        self.check()
    }

    /// A device that takes the output but has no speaker: a DJI Mic transmitter over Bluetooth.
    /// The receiver is a USB device with a headphone jack, a real output.
    nonisolated static func isMicOnlyOutput(_ device: AudioDevice.Device) -> Bool {
        let bluetooth = device.transportType == kAudioDeviceTransportTypeBluetooth
            || device.transportType == kAudioDeviceTransportTypeBluetoothLE
        return bluetooth && SettingsStore.MicrophonePriorityEntry.isDJIMic(uid: device.uid, name: device.name)
    }

    /// Where to move the output off a mic-only device: the first of the last real output, the
    /// output picked in Settings, the built-in speakers and any other real output that is
    /// connected; nil when there is none.
    nonisolated static func restoreTarget(
        lastGoodUID: String?,
        preferredUID: String?,
        outputs: [AudioDevice.Device]
    ) -> AudioDevice.Device? {
        let candidates = outputs.filter { $0.hasOutput && Self.isMicOnlyOutput($0) == false }
        for uid in [lastGoodUID, preferredUID].compactMap({ $0 }) {
            if let device = candidates.first(where: { $0.uid == uid }) { return device }
        }
        return candidates.first { $0.transportType == kAudioDeviceTransportTypeBuiltIn }
            ?? candidates.first { $0.transportType != kAudioDeviceTransportTypeVirtual }
    }

    private func check() {
        let preferredUID = SettingsStore.shared.preferredOutputDeviceUID
        let state = self.state
        CoreAudioHAL.background("mic_only_output_guard") {
            guard let current = AudioDevice.getDefaultOutputDevice() else { return }
            let outputs = AudioDevice.listOutputDevices()
            state.forgetDisconnected(present: Set(outputs.map(\.uid)))
            guard Self.isMicOnlyOutput(current) else {
                state.lastGoodUID = current.uid
                return
            }
            guard state.shouldMove(from: current.uid, now: ProcessInfo.processInfo.systemUptime) else {
                DebugLogger.shared.warning(
                    "OUTPUT_GUARD backoff device='\(current.name)': moved \(Self.backoffMoves) times in \(Int(Self.backoffWindow)) s, left alone until it disconnects",
                    source: "MicOnlyOutputGuard"
                )
                return
            }
            guard let target = Self.restoreTarget(lastGoodUID: state.lastGoodUID, preferredUID: preferredUID, outputs: outputs) else {
                DebugLogger.shared.warning(
                    "OUTPUT_GUARD output on mic-only '\(current.name)', no other output to restore",
                    source: "MicOnlyOutputGuard"
                )
                return
            }
            let ok = AudioDevice.setDefaultOutputDevice(uid: target.uid)
            DebugLogger.shared.info(
                "OUTPUT_GUARD output moved from='\(current.name)' to='\(target.name)' ok=\(ok)",
                source: "MicOnlyOutputGuard"
            )
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.systemOutputSettle) {
                CoreAudioHAL.background("mic_only_output_guard_system") {
                    guard let alerts = AudioDevice.getDefaultSystemOutputDevice(),
                          Self.isMicOnlyOutput(alerts)
                    else { return }
                    let ok = AudioDevice.setDefaultSystemOutputDevice(uid: target.uid)
                    DebugLogger.shared.info(
                        "OUTPUT_GUARD system_output moved from='\(alerts.name)' to='\(target.name)' ok=\(ok)",
                        source: "MicOnlyOutputGuard"
                    )
                }
            }
        }
    }

    /// Read and written only inside HAL lane jobs; the lock keeps it honest if that changes.
    nonisolated final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var _lastGoodUID: String?
        private var moves: [String: [TimeInterval]] = [:]
        private var backedOff: Set<String> = []

        var lastGoodUID: String? {
            get { self.lock.withLock { self._lastGoodUID } }
            set { self.lock.withLock { self._lastGoodUID = newValue } }
        }

        /// Records a move away from `uid`; false once it has been moved away from too often.
        func shouldMove(from uid: String, now: TimeInterval) -> Bool {
            self.lock.withLock {
                guard self.backedOff.contains(uid) == false else { return false }
                let recent = (self.moves[uid] ?? []).filter { now - $0 < MicOnlyOutputGuard.backoffWindow }
                guard recent.count < MicOnlyOutputGuard.backoffMoves else {
                    self.backedOff.insert(uid)
                    self.moves[uid] = nil
                    return false
                }
                self.moves[uid] = recent + [now]
                return true
            }
        }

        func forgetDisconnected(present: Set<String>) {
            self.lock.withLock {
                self.backedOff = self.backedOff.filter(present.contains)
                self.moves = self.moves.filter { present.contains($0.key) }
            }
        }
    }
}
