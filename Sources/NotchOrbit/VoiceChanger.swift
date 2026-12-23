import Accelerate
import AppKit
import AudioToolbox
import AVFoundation
import Combine
import CoreAudio
import QuartzCore
import os

// MARK: - Audio devices

/// An input or output device as CoreAudio lists it.
struct AudioDeviceInfo: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

enum AudioDevices {
    static func inputs() -> [AudioDeviceInfo] { devices(scope: kAudioObjectPropertyScopeInput) }
    static func outputs() -> [AudioDeviceInfo] { devices(scope: kAudioObjectPropertyScopeOutput) }

    /// The system's current default input / output device.
    static func defaultDevice(input: Bool) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != 0 else { return nil }
        return id
    }

    /// How the device is connected (`kAudioDeviceTransportType…`).
    static func transport(of id: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        return value
    }

    /// How good a guess a microphone is when neither the chosen one nor the system's is
    /// usable (lower is better). The built-in microphone always works. An iPhone used
    /// as a Continuity microphone is listed even when it delivers nothing, so it comes
    /// last among real ones; software devices are never a voice.
    static func fallbackRank(transport: UInt32) -> Int {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return 0
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless: return 2
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return 3
        default: return 1
        }
    }

    /// The best guess among `candidates`, keeping their order between equals.
    static func fallbackMicrophone(_ candidates: [AudioDeviceInfo], transport: (AudioDeviceInfo) -> UInt32) -> AudioDeviceInfo? {
        candidates.enumerated().min { a, b in
            let (ra, rb) = (fallbackRank(transport: transport(a.element)), fallbackRank(transport: transport(b.element)))
            return ra != rb ? ra < rb : a.offset < b.offset
        }?.element
    }

    static func name(of id: AudioDeviceID) -> String? { string(id, kAudioObjectPropertyName) }
    static func uid(of id: AudioDeviceID) -> String? { string(id, kAudioDevicePropertyDeviceUID) }

    /// Makes `id` the system's default input / output device.
    @discardableResult
    static func setDefaultDevice(_ id: AudioDeviceID, input: Bool) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = id
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                                UInt32(MemoryLayout<AudioDeviceID>.size), &device)
        if status != noErr { debugLog("[debug] voice changer: couldn't set default device", id, "status", status) }
        return status == noErr
    }

    /// Calls `handler` on the main queue whenever the system default input or output
    /// device changes. Keep the returned token alive for as long as you want callbacks.
    static func observeDefaultDevices(_ handler: @escaping () -> Void) -> () -> Void {
        var addresses = [
            AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain),
        ]
        let block: AudioObjectPropertyListenerBlock = { _, _ in handler() }
        for i in addresses.indices {
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addresses[i], DispatchQueue.main, block)
        }
        return {
            for i in addresses.indices {
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addresses[i], DispatchQueue.main, block)
            }
        }
    }

    /// Names of virtual loopback drivers: whatever is played into them comes back out
    /// of their input side, which is how the changed voice becomes a "microphone".
    static let loopbackMarkers = ["BlackHole", "Loopback", "VB-Cable", "Soundflower"]

    static func isLoopback(_ device: AudioDeviceInfo) -> Bool {
        device.uid == virtualMicrophoneUID || device.uid == driverMicrophoneUID
            || loopbackMarkers.contains { device.name.localizedCaseInsensitiveContains($0) }
    }

    /// The device other apps see when "Use as Mic" is on. It's a public (system-wide)
    /// aggregate wrapping the loopback driver, so it carries NotchOrbit's own name in
    /// every microphone picker instead of "BlackHole 2ch". Public aggregates persist in
    /// coreaudiod even if the creating process dies, so look for an existing one first.
    static let virtualMicrophoneUID = "com.talha.NotchOrbit.microphone"
    static let virtualMicrophoneName = "Notch Orbit Mic"

    /// NotchOrbit's own loopback driver (Driver/build-driver.sh), when it is installed.
    /// It has two devices that share one buffer: a microphone other apps see, called
    /// "Notch Orbit Mic", and a hidden output-only "feed" that NotchOrbit plays the voice
    /// into. With it there is one entry in other apps' pickers, it stays there whether
    /// NotchOrbit runs or not, and no aggregate device or separate loopback is needed.
    static let driverMicrophoneUID = "NotchOrbitMic_UID"
    static let driverFeedUID = "NotchOrbitMic_2_UID"

    static func driverMicrophone() -> AudioDeviceInfo? {
        inputs().first { $0.uid == driverMicrophoneUID }
    }

    /// The device with this UID, including hidden ones, which the device list leaves out.
    static func device(forUID uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var reference = uid as CFString
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &reference) { qualifier in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), qualifier, &size, &id)
        }
        return status == noErr && id != 0 ? id : nil
    }

    /// The output device the voice is played into for this UID: one from the device
    /// list, or the driver's hidden feed.
    static func outputDevice(forUID uid: String, in outputs: [AudioDeviceInfo]) -> AudioDeviceID? {
        outputs.first { $0.uid == uid }?.id ?? (uid == driverFeedUID ? device(forUID: uid) : nil)
    }

    /// What Settings shows as the virtual audio device: the driver's microphone if it is
    /// installed, else a loopback device such as BlackHole.
    static func virtualDevice() -> AudioDeviceInfo? { driverMicrophone() ?? loopbackDevice() }

    /// Whether a published device found in coreaudiod can be used as it is. One left
    /// behind by an earlier version (or a crash) under another name is replaced, so
    /// other apps never list the old name.
    static func isCurrentVirtualMicrophone(name: String) -> Bool { name == virtualMicrophoneName }

    static func virtualMicrophone() -> AudioDeviceInfo? {
        inputs().first { $0.uid == virtualMicrophoneUID }
    }

    /// Publishes the "Notch Orbit Mic" device around `loopback` (or returns the
    /// one already published).
    static func publishVirtualMicrophone(wrapping loopback: AudioDeviceInfo) -> AudioDeviceInfo? {
        if let existing = virtualMicrophone() {
            if isCurrentVirtualMicrophone(name: existing.name) { return existing }
            AudioHardwareDestroyAggregateDevice(existing.id)
        }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: virtualMicrophoneName,
            kAudioAggregateDeviceUIDKey: virtualMicrophoneUID,
            kAudioAggregateDeviceIsPrivateKey: 0,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceMainSubDeviceKey: loopback.uid,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: loopback.uid]],
        ]
        var id = AudioObjectID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr, id != 0 else {
            debugLog("[debug] virtual microphone: couldn't publish device, status", status)
            return nil
        }
        // coreaudiod lists the new device a moment later.
        for _ in 0..<10 {
            if let made = virtualMicrophone() { return made }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return AudioDeviceInfo(id: id, uid: virtualMicrophoneUID, name: virtualMicrophoneName)
    }

    /// Removes the published device so it doesn't linger (silent) in other apps' pickers.
    static func unpublishVirtualMicrophone() {
        // Looked up by UID as well: once its loopback driver is gone the aggregate has no
        // input left, so it is no longer in the list of inputs, but apps still show it.
        guard let id = virtualMicrophone()?.id ?? device(forUID: virtualMicrophoneUID) else { return }
        let status = AudioHardwareDestroyAggregateDevice(id)
        if status != noErr { debugLog("[debug] virtual microphone: couldn't remove device, status", status) }
    }

    /// The loopback device to route the changed voice through, if one is installed
    /// (it must have both an output and an input side). BlackHole 2ch is preferred.
    static func loopbackDevice() -> AudioDeviceInfo? {
        let inputUIDs = Set(inputs().map(\.uid))
        let candidates = outputs().filter { isLoopback($0) && inputUIDs.contains($0.uid) }
        return candidates.first { $0.name.contains("2ch") } ?? candidates.first
    }

    /// A private aggregate of one input and one output device. AVAudioEngine's I/O
    /// unit serves both directions from a single device, so to pair an arbitrary
    /// microphone with an arbitrary output the two are wrapped in an aggregate (the
    /// same thing CoreAudio does for the default pair). Destroy it with
    /// `AudioHardwareDestroyAggregateDevice` when done.
    static func makeAggregate(inputUID: String, outputUID: String, tag: String = "voice") -> AudioDeviceID? {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchOrbit Voice",
            kAudioAggregateDeviceUIDKey: "com.talha.NotchOrbit.\(tag).\(ProcessInfo.processInfo.processIdentifier)",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: inputUID, kAudioSubDeviceDriftCompensationKey: 1],
                [kAudioSubDeviceUIDKey: outputUID],
            ],
        ]
        var id = AudioObjectID(0)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr, id != 0 else {
            debugLog("[debug] voice changer: couldn't create aggregate device, status", status)
            return nil
        }
        return id
    }

    private static func devices(scope: AudioObjectPropertyScope) -> [AudioDeviceInfo] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard channelCount(id, scope: scope) > 0,
                  let uid = string(id, kAudioDevicePropertyDeviceUID),
                  let name = string(id, kAudioObjectPropertyName),
                  // CoreAudio's own default-pair aggregates aren't meant to be picked,
                  // and the published Notch Orbit Mic is only ever an input.
                  !name.hasPrefix("CADefaultDeviceAggregate"),
                  scope == kAudioObjectPropertyScopeInput || uid != virtualMicrophoneUID else { return nil }
            return AudioDeviceInfo(id: id, uid: uid, name: name)
        }
    }

    private static func channelCount(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

// MARK: - Effect recipes

/// Node settings that make up one `VoiceEffect`. Mixes are 0–100 %.
struct VoiceEffectParams {
    var pitch: Float = 0                                   // cents
    var distortionPreset: AVAudioUnitDistortionPreset?
    var distortionMix: Float = 0
    var distortionPreGain: Float = -6                      // dB
    var delayTime: TimeInterval = 0
    var delayFeedback: Float = 0                           // %
    var delayLowPass: Float = 15000                        // Hz
    var delayMix: Float = 0
    var reverbPreset: AVAudioUnitReverbPreset = .mediumRoom
    var reverbMix: Float = 0
    var highPass: Float?                                   // Hz; cuts lows below
    var lowPass: Float?                                    // Hz; cuts highs above
}

extension VoiceEffect {
    var params: VoiceEffectParams {
        switch self {
        case .normal:
            return VoiceEffectParams()
        case .deep:
            return VoiceEffectParams(pitch: -500, reverbPreset: .smallRoom, reverbMix: 12)
        case .chipmunk:
            return VoiceEffectParams(pitch: 700)
        case .robot:
            // A very short, strongly fed-back delay rings like a comb filter; the
            // decimator adds the synthetic crunch.
            return VoiceEffectParams(distortionPreset: .multiDecimated2, distortionMix: 30,
                                     delayTime: 0.008, delayFeedback: 72, delayLowPass: 4500, delayMix: 55)
        case .echo:
            return VoiceEffectParams(delayTime: 0.33, delayFeedback: 42, delayLowPass: 8000, delayMix: 45)
        case .cathedral:
            return VoiceEffectParams(reverbPreset: .cathedral, reverbMix: 65)
        case .radio:
            return VoiceEffectParams(distortionPreset: .speechRadioTower, distortionMix: 40,
                                     highPass: 500, lowPass: 3200)
        case .alien:
            return VoiceEffectParams(pitch: 300, distortionPreset: .speechAlienChatter, distortionMix: 35,
                                     delayTime: 0.05, delayFeedback: 30, delayLowPass: 6000, delayMix: 25)
        case .monster:
            return VoiceEffectParams(pitch: -1000, distortionPreset: .multiBrokenSpeaker, distortionMix: 20,
                                     reverbPreset: .largeHall, reverbMix: 25)
        case .underwater:
            return VoiceEffectParams(pitch: -150, reverbPreset: .largeRoom2, reverbMix: 35, lowPass: 450)
        case .telephone:
            // The band a phone line carries, nothing else.
            return VoiceEffectParams(highPass: 300, lowPass: 3400)
        case .megaphone:
            return VoiceEffectParams(distortionPreset: .drumsLoFi, distortionMix: 30,
                                     delayTime: 0.11, delayFeedback: 10, delayLowPass: 3500, delayMix: 18,
                                     highPass: 450, lowPass: 3800)
        case .stadium:
            return VoiceEffectParams(delayTime: 0.18, delayFeedback: 35, delayLowPass: 6000, delayMix: 30,
                                     reverbPreset: .largeHall2, reverbMix: 45)
        case .ghost:
            return VoiceEffectParams(pitch: -300, delayTime: 0.25, delayFeedback: 55, delayLowPass: 5000, delayMix: 35,
                                     reverbPreset: .cathedral, reverbMix: 50, highPass: 200)
        case .villain:
            return VoiceEffectParams(pitch: -350, distortionPreset: .multiDistortedCubed, distortionMix: 12,
                                     reverbPreset: .largeChamber, reverbMix: 30)
        }
    }
}

// MARK: - Engine

/// Single-channel FIFO between the input sink and the output source. Both sides run
/// on realtime audio threads; the critical sections are a short memcpy each.
///
/// The two sides run on different clocks, so when the microphone runs slightly fast
/// the FIFO slowly fills. Left alone it would fill to capacity and stay there, and the
/// voice would then always be that much late. Instead, once more than `highWater`
/// frames are waiting, the oldest are dropped until `target` are left.
final class VoiceRingBuffer {
    private let capacity: Int
    private let highWater: Int
    private let target: Int
    private let data: UnsafeMutablePointer<Float>
    private var readIndex = 0
    private var writeIndex = 0
    private var count = 0
    private var lock = os_unfair_lock()

    init(capacity: Int, highWater: Int? = nil, target: Int? = nil) {
        self.capacity = capacity
        self.highWater = min(capacity, highWater ?? capacity)
        self.target = min(self.highWater, target ?? capacity)
        data = .allocate(capacity: capacity)
        data.initialize(repeating: 0, count: capacity)
    }

    deinit { data.deallocate() }

    /// Frames waiting to be read.
    var available: Int {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return count
    }

    /// Appends `n` frames; the oldest frames are dropped when the backlog passes the
    /// high-water mark (down to the target) or the FIFO is full, so the latency stays
    /// bounded if the input clock runs ahead of the output clock.
    func write(_ source: UnsafePointer<Float>, count n: Int) {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        var n = n
        var src = source
        if n > capacity { src += n - capacity; n = capacity }
        var drop = 0
        if count + n > highWater { drop = count - min(count, max(0, target - n)) }
        drop = max(drop, count + n - capacity)
        if drop > 0 {
            readIndex = (readIndex + drop) % capacity
            count -= drop
        }
        let first = min(n, capacity - writeIndex)
        (data + writeIndex).update(from: src, count: first)
        if n > first { data.update(from: src + first, count: n - first) }
        writeIndex = (writeIndex + n) % capacity
        count += n
    }

    /// Fills `destination` with `n` frames, zero-padding when there aren't enough.
    func read(into destination: UnsafeMutablePointer<Float>, count n: Int) {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        let available = min(n, count)
        let first = min(available, capacity - readIndex)
        destination.update(from: data + readIndex, count: first)
        if available > first { (destination + first).update(from: data, count: available - first) }
        if available < n { (destination + available).update(repeating: 0, count: n - available) }
        readIndex = (readIndex + available) % capacity
        count -= available
    }
}

/// A value read and written from more than one thread.
final class Locked<Value> {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) { self.value = value }

    func get() -> Value {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    @discardableResult
    func update(_ change: (inout Value) -> Void) -> Value {
        lock.lock(); defer { lock.unlock() }
        change(&value)
        return value
    }
}

/// Stops a chain that keeps restarting (a device that flips back and forth, a
/// microphone that never delivers) from restarting forever: at most `limit` restarts
/// in any `window` seconds.
struct RestartLimiter {
    var limit: Int
    var window: TimeInterval
    private var times: [TimeInterval] = []

    /// Written out because of `times`: before Swift 6.4 a private stored property makes
    /// the synthesised memberwise initialiser private, and the tests need this one.
    init(limit: Int = 5, window: TimeInterval = 20) {
        self.limit = limit
        self.window = window
    }

    /// Records a restart at `now` and says whether it may go ahead.
    mutating func allow(now: TimeInterval) -> Bool {
        times.removeAll { now - $0 > window }
        guard times.count < limit else { return false }
        times.append(now)
        return true
    }

    mutating func reset() { times = [] }
}

/// Watches the audio callbacks of a running chain. Fed the callback counters every
/// couple of seconds, it says what has stalled: a playback engine that stopped pulling
/// is started again in place; a microphone that stopped delivering for two checks in a
/// row, or a playback engine that is still stalled after being started again, needs the
/// chain rebuilt.
struct VoiceHealth {
    enum Verdict: Equatable { case healthy, resumePlayback, restartCapture, restartPlayback }

    private var lastSink: Int
    private var lastSource: Int
    private var quietChecks = 0
    private var stalledChecks = 0

    init(sink: Int, source: Int) {
        lastSink = sink
        lastSource = source
    }

    mutating func check(sink: Int, source: Int) -> Verdict {
        defer { lastSink = sink; lastSource = source }
        quietChecks = sink == lastSink ? quietChecks + 1 : 0
        stalledChecks = source == lastSource ? stalledChecks + 1 : 0
        if quietChecks >= 2 {
            quietChecks = 0
            stalledChecks = 0
            return .restartCapture
        }
        // Starting a stopped engine again is tried first. An engine that says it is
        // running but still isn't pulling audio is not helped by that, so the second
        // stalled check in a row rebuilds the chain.
        if stalledChecks >= 2 {
            stalledChecks = 0
            return .restartPlayback
        }
        return stalledChecks == 1 ? .resumePlayback : .healthy
    }
}

/// What happens after the chain fails. While "Use as Mic" is on, a call is reading the
/// changed voice, so a failure must not be final: the chain is started again after a
/// growing delay (and straight away when the audio devices change), for as long as the
/// feature stays on. Without it the failure is shown and the Mic tab is where it is retried.
struct VoiceRecovery {
    static let delays: [TimeInterval] = [2, 4, 8, 15, 30]
    private(set) var attempts = 0

    static func applies(useAsMicrophone: Bool) -> Bool { useAsMicrophone }

    /// The wait before the next retry: 2, 4, 8, 15, then 30 seconds every time.
    mutating func nextDelay() -> TimeInterval {
        defer { attempts += 1 }
        return Self.delays[min(attempts, Self.delays.count - 1)]
    }

    mutating func reset() { attempts = 0 }
}

/// Microphone → effects → output. Runs while the panel's Mic tab is open (and, if
/// "stay on" is set, keeps going with playthrough after the panel closes, or always
/// while "use as microphone" is on). The processed voice feeds a level meter and can
/// be recorded to an .m4a file.
///
/// Two engines. The *capture* engine owns the microphone: with echo cancellation on it
/// runs Apple's voice-processing I/O on the system default mic and output, which
/// removes whatever the speakers are playing (the other side of a call) from the mic
/// signal; otherwise a plain I/O unit on the chosen mic. It drops frames into a small
/// ring buffer. The *playback* engine pulls them out through the effect chain and
/// renders to the chosen output device — speakers / headphones for playthrough, or a
/// loopback device (BlackHole…) that other apps use as their microphone.
///
/// Why not one engine: AVAudioEngine refuses to wire the input node (even via a
/// mixer) into a converter-type unit such as AVAudioUnitTimePitch, a tap would add
/// 100 ms of latency, and the voice-processing unit only works on the default devices
/// while the effect output has to go somewhere else. The reverb on macOS only renders
/// stereo, so the chain is mono up to the reverb and stereo after it.
///
/// Threads. Building, starting and stopping the engines, and every CoreAudio device
/// query, block for anything from tens of milliseconds to seconds (a Bluetooth headset
/// changing profile), so none of it runs on the main thread: it all happens on
/// `audioQueue`, which owns the engines. The main thread owns what the UI sees (the
/// published state, `settings`, recording) and hands the queue a `generation` number
/// with each start; results from a start that has been superseded are dropped. A start
/// that never comes back is reported as a failure after `startTimeout` instead of
/// leaving the tab on "starting", a running chain is checked every two seconds for
/// stalled callbacks, and restarts are rate-limited so a flapping device can't loop.
final class VoiceChanger: ObservableObject {
    private static var instance: VoiceChanger?

    /// Created on first use: the Mic tab, "Use as Mic", or the Settings window.
    static var shared: VoiceChanger {
        if let instance { return instance }
        let made = VoiceChanger()
        instance = made
        return made
    }

    /// The engine if anything has used it yet; callers that only need to tidy up or
    /// inspect state use this so they don't bring the audio system up themselves.
    static var current: VoiceChanger? { instance }

    enum State: Equatable {
        case idle, starting, running, failed(String)

        var message: String? {
            if case .failed(let text) = self { return text }
            return nil
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isRecording = false
    private(set) var recordingStartedAt: Date?
    /// Name of the microphone currently in use (once running).
    @Published private(set) var inputName: String?
    /// The sound, song or video being played into the voice, if any.
    @Published private(set) var nowPlaying: URL?
    /// Why the ticked apps' sound can't be heard (no Screen Recording access…), if it can't.
    @Published private(set) var appSoundProblem: String?
    /// Why a file couldn't be played; called on the main thread.
    var onMediaError: ((String) -> Void)?
    /// True while the capture engine runs with Apple's echo cancellation.
    @Published private(set) var echoCancellationActive = false
    /// Levels of the processed voice (RMS and peak, linear 0…1), on the main thread, ~10×/s.
    var onLevel: ((Float, Float) -> Void)? {
        didSet { meteringWanted = onLevel != nil }
    }

    var settings = MicSettings() {
        didSet {
            guard settings != oldValue else { return }
            applyParameters()
            let rebuild = settings.inputDeviceUID != oldValue.inputDeviceUID
                || settings.outputDeviceUID != oldValue.outputDeviceUID
                || settings.echoCancellation != oldValue.echoCancellation
            if rebuild, wantsRunning { relaunch() }
            reconcile()
        }
    }

    /// True while the panel's Mic tab is showing. Opening it "arms" the engine; with
    /// stay-on it keeps running after the tab closes until playthrough is switched off.
    var panelOpen = false {
        didSet {
            guard panelOpen != oldValue else { return }
            if panelOpen { armed = true }
            reconcile()
        }
    }

    /// Microphone side, feeding the ring buffer: either Apple's voice-processing I/O
    /// unit (echo cancellation) or an AVAudioEngine input node → sink.
    private enum Capture {
        case voiceProcessing(VoiceProcessingCapture)
        case engine(AVAudioEngine, aggregate: AudioDeviceID?)

        var isRunning: Bool {
            switch self {
            case .voiceProcessing(let capture): return capture.isRunning
            case .engine(let engine, _): return engine.isRunning
            }
        }

        func stop() {
            switch self {
            case .voiceProcessing(let capture):
                capture.stop()
            case .engine(let engine, let aggregate):
                engine.stop()
                if let aggregate { AudioHardwareDestroyAggregateDevice(aggregate) }
            }
        }
    }

    /// Effect side: source ← ring buffer → effects → wet → output device.
    private struct Playback {
        let engine: AVAudioEngine
        let source: AVAudioSourceNode
        let pitch = AVAudioUnitTimePitch()
        let distortion = AVAudioUnitDistortion()
        let eq = AVAudioUnitEQ(numberOfBands: 2)
        let delay = AVAudioUnitDelay()
        let reverb = AVAudioUnitReverb()
        /// Post-effects stereo mix; tapped for metering and recording.
        let wet = AVAudioMixerNode()
        /// Plays sounds, music and video sound tracks into `wet`, after the voice effects.
        let player = AVAudioPlayerNode()
        /// Mute, noise gate and boost, run on the samples as the source hands them over.
        let dynamics: VoiceDynamics
        let stereo: AVAudioFormat
        /// Private aggregate created for an output-only device (the I/O unit wants both sides).
        let aggregate: AudioDeviceID?
    }

    private typealias Route = (input: String, output: String?, defaultOutput: String?, pinnedCapture: Bool)

    // ---- Main thread ----
    private var armed = false
    private var wantsRunning = false
    private var storeSubscription: AnyCancellable?
    private var deviceListener: (() -> Void)?
    private var restartWork: DispatchWorkItem?
    private var restarts = RestartLimiter()
    private var recovery = VoiceRecovery()
    private var recoveryWork: DispatchWorkItem?
    private var healthyChecks = 0
    /// Counts plays and stops, so a file that finishes loading (or playing) after
    /// another was chosen doesn't change what the list shows.
    private var mediaToken = 0
    private var healthTimer: Timer?
    /// Sample rate of the running chain, for recordings.
    private var runningSampleRate: Double?
    private var loggedFirstBuffer = false

    // ---- Shared ----
    /// Counts starts and stops. A result from the audio queue is only applied while the
    /// generation it was started with is still the current one.
    private let generation = Locked(0)
    private let fileLock = NSLock()
    private var file: AVAudioFile?
    private var fileURL: URL?
    /// Callbacks seen on the audio threads (plain counters: a lost increment is harmless).
    private var sinkCalls = 0
    private var sourceCalls = 0
    private var tapCalls = 0
    /// Whether anything is showing the level meter. Read on the tap thread, so the
    /// levels are only worked out and sent to the main thread while the Mic tab is open.
    private var meteringWanted = false

    // ---- Audio queue ----
    /// Owns the engines. Everything that touches them or asks CoreAudio about devices runs here.
    private let audioQueue = DispatchQueue(label: "NotchOrbit.voice", qos: .userInitiated)
    private var capture: Capture?
    private var playback: Playback?
    /// AVAudioEngine stops itself when its device's configuration changes (sample rate,
    /// channel layout, Bluetooth re-negotiation…); these observers restart the chain.
    private var engineObservers: [NSObjectProtocol] = []
    /// The routing the running chain was built for: real mic UID, chosen output UID and
    /// the default output UID (which the plain capture engine pairs the mic with).
    private var activeRoute: Route?
    /// Sound from the apps ticked under Settings › Microphone. It has its own ring
    /// buffer, which the chain's source adds to the microphone's before the effects.
    private var appRing: VoiceRingBuffer?
    private var appCapture: SystemAudioCapture?
    /// The apps the running capture was started for (nil: not started).
    private var capturedApps: [String]?
    /// The settings last pushed into the chain, for restarting the app capture.
    private var appliedSettings = MicSettings()
    /// Scratch space for adding the apps' sound in the source; lives as long as the chain.
    private var appScratch: UnsafeMutablePointer<Float>? {
        didSet { oldValue?.deallocate() }
    }
    private var appObservers: [NSObjectProtocol] = []
    /// While the voice goes into a call it is played into a device nobody can hear. The
    /// monitor is a second, small engine on the system's output that plays a copy, so
    /// Play Through still means "let me hear it".
    private struct Monitor {
        let engine: AVAudioEngine
        /// Set when the copy comes from the meter's tap (the fallback); nil when the
        /// engine reads the call's microphone itself.
        let ring: VoiceRingBuffer?
        /// The private device pairing the call's microphone with the speakers.
        let aggregate: AudioDeviceID?
        /// The output it was built for, to notice when the system's output moves.
        let outputUID: String?
    }
    private var monitor: Monitor?
    private var monitorObserver: NSObjectProtocol?
    /// The monitor's buffer as the tap thread sees it; guarded by `fileLock`.
    private var monitorRing: VoiceRingBuffer?
    /// Tap thread only.
    private var monitorMix: [Float] = []
    /// The file the player is reading. Kept so a video's exported sound track lives as
    /// long as it is playing.
    private var mediaSource: MediaSource?
    private let mediaQueue = DispatchQueue(label: "NotchOrbit.voice.media", qos: .userInitiated)

    /// Bounds the capture → playback latency (clock drift between two devices; the FIFO
    /// trims itself back to `ringTarget` when it passes `ringHighWater`).
    private static let ringCapacity = 8192
    static let ringHighWater = 4096
    static let ringTarget = 1024
    /// Longest a start may take before it is reported as failed. Echo cancellation's
    /// three attempts take up to about six seconds.
    private static let startTimeout: TimeInterval = 12

    private static let deniedMessage = "Microphone access is off. Allow NotchOrbit in System Settings › Privacy & Security › Microphone."

    private init() {
        // Follow the Mic settings wherever they are changed (panel, Settings window, menu).
        storeSubscription = SettingsStore.shared.$settings.map(\.stats.mic).removeDuplicates()
            .sink { [weak self] in self?.settings = $0 }
        // FaceTime's microphone picker changes the *system* input device. If that lands on
        // the loopback device while we run, the capture must move to the real mic again.
        deviceListener = AudioDevices.observeDefaultDevices { [weak self] in self?.devicesChanged() }
        // A ticked app that opens or quits changes what there is to listen to.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            appObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, self.settings.convertedApps.contains(id) else { return }
                let settings = self.settings
                // A moment for the app to appear in (or leave) the list of capturable apps.
                self.audioQueue.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.syncAppCapture(settings, force: true) }
            })
        }
    }

    private func devicesChanged() {
        let settings = self.settings
        let wants = wantsRunning
        // A chain that failed while a call depends on it gets another go as soon as the
        // devices move (a headset finishing its switch to call mode, a mic plugged in).
        if case .failed = state, VoiceRecovery.applies(useAsMicrophone: settings.useAsMicrophone) { scheduleRecovery(after: 1) }
        guard wants || settings.useAsMicrophone else { return }
        audioQueue.async { [weak self] in
            guard let self else { return }
            // macOS moves the system input itself (AirPods connecting, a USB mic plugged in);
            // while "use as microphone" is on, calls must keep reading the loopback device.
            if settings.useAsMicrophone, let realMic = VirtualMicrophone.reassert() {
                DispatchQueue.main.async { SettingsStore.shared.settings.stats.mic.restoreInputDeviceUID = realMic }
            }
            guard wants else { return }
            if let route = self.activeRoute, Self.routeStillValid(route, settings: settings) {
                debugLog("[debug] voice changer: default audio device changed, routing unchanged, keeping the chain")
                self.resumePlaybackIfStopped()
                self.refreshMonitor()
            } else {
                self.requestRestart("default audio device changed")
            }
        }
    }

    /// Whether the chain built for `route` would be built the same way now. Audio queue.
    private static func routeStillValid(_ route: Route, settings: MicSettings) -> Bool {
        let inputs = AudioDevices.inputs()
        guard let realMic = Self.realMicrophone(settings: settings, inputs: inputs), realMic.uid == route.input else { return false }
        let outputUID = settings.outputDeviceUID.flatMap { uid in AudioDevices.outputDevice(forUID: uid, in: AudioDevices.outputs()) != nil ? uid : nil }
        guard outputUID == route.output else { return false }
        // The voice-processing capture follows the default output on its own (it's the echo
        // reference); the plain engine pairs the mic with it explicitly, so it must restart.
        if !route.pinnedCapture, AudioDevices.defaultDevice(input: false).flatMap(AudioDevices.uid(of:)) != route.defaultOutput { return false }
        return true
    }

    /// AVAudioEngine stops itself on a configuration change; start it again in place
    /// rather than rebuilding the capture (which would flip Bluetooth profiles again).
    /// Audio queue.
    private func resumePlaybackIfStopped() {
        guard let playback, !playback.engine.isRunning else { return }
        do {
            try playback.engine.start()
            debugLog("[debug] voice changer: playback engine resumed")
        } catch {
            debugLog("[debug] voice changer: playback engine couldn't resume:", error.localizedDescription)
            requestRestart("playback engine couldn't resume")
        }
    }

    /// From any thread: ask the main thread for a restart.
    private func requestRestart(_ reason: String) {
        DispatchQueue.main.async { [weak self] in self?.scheduleRestart(reason) }
    }

    private func scheduleRestart(_ reason: String) {
        guard wantsRunning else { return }
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wantsRunning else { return }
            guard self.restarts.allow(now: CACurrentMediaTime()) else {
                self.fail("The audio devices keep changing, so the microphone was stopped. Reopen the Mic tab to try again.")   // retried by itself while Use as Mic is on
                return
            }
            debugLog("[debug] voice changer: restarting the chain:", reason)
            self.relaunch()
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// The microphone to listen to: the chosen one, else the system default, but never a
    /// loopback device (that would be our own output). Falls back to any real input.
    static func realMicrophone(settings: MicSettings, inputs: [AudioDeviceInfo]) -> AudioDeviceInfo? {
        let chosen = settings.inputDeviceUID.flatMap { uid in inputs.first { $0.uid == uid } }
        let systemDefault = AudioDevices.defaultDevice(input: true).flatMap { id in inputs.first { $0.id == id } }
        let remembered = settings.restoreInputDeviceUID.flatMap { uid in inputs.first { $0.uid == uid } }
        return [chosen, systemDefault, remembered].compactMap { $0 }.first { !AudioDevices.isLoopback($0) }
            ?? AudioDevices.fallbackMicrophone(inputs.filter { !AudioDevices.isLoopback($0) }) { AudioDevices.transport(of: $0.id) }
    }

    // MARK: Lifecycle (main thread)

    private func reconcile() {
        let should = panelOpen || (armed && settings.stayOn && settings.playthrough) || settings.useAsMicrophone
        if Debug.enabled {
            debugLog("[debug] voice changer reconcile: panelOpen", panelOpen, "armed", armed, "should", should, "wantsRunning", wantsRunning, "state", state)
        }
        if should {
            startIfNeeded()
        } else {
            armed = false
            stop()
        }
    }

    private func startIfNeeded() {
        guard !wantsRunning else { return }
        wantsRunning = true
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
            fail("The microphone needs the app bundle. Build with build.sh and launch NotchOrbit.app.", retry: false)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            launch()
        case .notDetermined:
            state = .starting
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, self.wantsRunning else { return }
                    if granted { self.launch() } else { self.fail(Self.deniedMessage, retry: false) }
                }
            }
        default:
            fail(Self.deniedMessage, retry: false)
        }
    }

    /// Starts listening as if the panel had been opened (used when "use as microphone"
    /// is on at launch, so calls get the changed voice without opening the panel).
    func startInBackground() {
        armed = true
        reconcile()
    }

    /// Stops listening, finishing any recording first. Returns at once; the engines are
    /// taken down on the audio queue.
    func stop() {
        guard wantsRunning || state != .idle else { return }
        if Debug.enabled { debugLog("[debug] voice changer stop") }
        wantsRunning = false
        restartWork?.cancel()
        recoveryWork?.cancel()
        restarts.reset()
        recovery.reset()
        invalidateChain()
        state = .idle
        inputName = nil
        echoCancellationActive = false
    }

    /// Builds a fresh chain for the current settings (the old one is taken down first).
    private func relaunch() {
        _ = finishRecording()
        wantsRunning = false
        startIfNeeded()
    }

    private func launch() {
        let generation = self.generation.update { $0 += 1 }
        let settings = self.settings
        recoveryWork?.cancel()
        healthTimer?.invalidate()
        healthTimer = nil
        runningSampleRate = nil
        loggedFirstBuffer = false
        state = .starting
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startTimeout) { [weak self] in
            guard let self, self.generation.get() == generation, self.state == .starting else { return }
            self.fail("The audio system didn't respond. Check the microphone and output in Settings › Microphone, then reopen the Mic tab.")
        }
        audioQueue.async { [weak self] in self?.buildChain(settings: settings, generation: generation) }
    }

    /// Drops whatever chain exists or is being built: its results are ignored from here on.
    private func invalidateChain() {
        generation.update { $0 += 1 }
        _ = finishRecording()
        healthTimer?.invalidate()
        healthTimer = nil
        runningSampleRate = nil
        audioQueue.async { [weak self] in self?.teardownChain() }
    }

    /// Reports a failure. The chain is no longer wanted after it, so the next reason to
    /// run (the Mic tab opening, a setting changing, a retry) starts it afresh; before,
    /// a failed chain still counted as wanted and nothing ever started it again.
    private func fail(_ message: String, retry: Bool = true) {
        invalidateChain()
        wantsRunning = false
        state = .failed(message)
        echoCancellationActive = false
        debugLog("[debug] voice changer:", message)
        if retry, VoiceRecovery.applies(useAsMicrophone: settings.useAsMicrophone) {
            scheduleRecovery(after: recovery.nextDelay())
        }
    }

    private func scheduleRecovery(after delay: TimeInterval) {
        recoveryWork?.cancel()
        debugLog("[debug] voice changer: trying again in", delay, "s")
        let work = DispatchWorkItem { [weak self] in
            guard let self, case .failed = self.state else { return }
            self.reconcile()
        }
        recoveryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Applies a result from the audio queue on the main thread, unless the chain it
    /// belongs to has been stopped or replaced in the meantime.
    private func publish(_ generation: Int, _ change: @escaping (VoiceChanger) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation.get() == generation else { return }
            change(self)
        }
    }

    private func didStart() {
        state = .running
        healthyChecks = 0
        var health = VoiceHealth(sink: sinkCalls, source: sourceCalls)
        healthTimer?.invalidate()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.state == .running else { return }
            switch health.check(sink: self.sinkCalls, source: self.sourceCalls) {
            case .healthy:
                // Ten seconds of sound: whatever made the chain fail before is over.
                self.healthyChecks += 1
                if self.healthyChecks == 5 { self.recovery.reset() }
            case .resumePlayback:
                self.audioQueue.async { [weak self] in self?.resumePlaybackIfStopped() }
            case .restartCapture:
                self.scheduleRestart("the microphone stopped delivering audio")
            case .restartPlayback:
                self.scheduleRestart("the output stopped taking audio")
            }
        }
        healthTimer?.tolerance = 0.5
    }

    // MARK: Engines (audio queue)

    private func teardownChain() {
        stopMonitor()
        stopAppCapture()
        if let playback {
            playback.wet.removeTap(onBus: 0)
            playback.player.stop()
            playback.engine.stop()
            // Whatever was playing went with the chain.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.nowPlaying != nil else { return }
                self.mediaToken += 1
                self.nowPlaying = nil
            }
            if let aggregate = playback.aggregate { AudioHardwareDestroyAggregateDevice(aggregate) }
        }
        // Freed only now: the playback engine's render block reads the app sound into
        // this buffer until the engine has stopped.
        appRing = nil
        appScratch = nil
        capture?.stop()
        engineObservers.forEach(NotificationCenter.default.removeObserver)
        engineObservers = []
        activeRoute = nil
        playback = nil
        capture = nil
        scratch = nil
        mediaSource = nil
    }

    private func watchConfiguration(of engine: AVAudioEngine, label: String) {
        let token = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                                           queue: nil) { [weak self] _ in
            self?.audioQueue.async { [weak self] in
                guard let self else { return }
                debugLog("[debug] voice changer:", label, "engine configuration changed")
                if engine === self.playback?.engine {
                    self.resumePlaybackIfStopped()
                } else if case .engine(let current, _) = self.capture, current === engine {
                    self.requestRestart("capture engine configuration changed")
                }
            }
        }
        engineObservers.append(token)
    }

    /// A build that can't finish: take down what was built and report why.
    private func abandonBuild(_ message: String, generation: Int) {
        teardownChain()
        publish(generation) { $0.fail(message) }
    }

    private func buildChain(settings: MicSettings, generation: Int, allowVoiceProcessing: Bool = true) {
        let began = CACurrentMediaTime()
        teardownChain()
        // Stopped or restarted while this start waited its turn on the queue.
        guard self.generation.get() == generation else { return }
        let inputs = AudioDevices.inputs()
        let outputs = AudioDevices.outputs()
        let outputID = settings.outputDeviceUID.flatMap { uid in AudioDevices.outputDevice(forUID: uid, in: outputs) }
        let defaultInput = AudioDevices.defaultDevice(input: true)
        let defaultOutput = AudioDevices.defaultDevice(input: false)
        let ring = VoiceRingBuffer(capacity: Self.ringCapacity, highWater: Self.ringHighWater, target: Self.ringTarget)

        // ---- Capture ----
        guard let realMic = Self.realMicrophone(settings: settings, inputs: inputs) else {
            abandonBuild("No microphone found on this Mac.", generation: generation)
            return
        }
        var capture: Capture?
        var captureRate: Double = 0
        var pendingVoiceProcessing: VoiceProcessingCapture?
        if settings.echoCancellation, allowVoiceProcessing {
            // Apple's voice processing: the echo reference is the system default output.
            // The input side is pinned to the real mic, because the system default input
            // is the loopback device while "use as microphone" is on.
            let pin = realMic.id != defaultInput ? realMic.id : nil
            if let vp = VoiceProcessingCapture(ring: ring, inputDevice: pin, queue: audioQueue,
                                               counter: { [weak self] in self?.sinkCalls += 1 }) {
                capture = .voiceProcessing(vp)
                captureRate = VoiceProcessingCapture.sampleRate
                pendingVoiceProcessing = vp
            } else {
                debugLog("[debug] voice changer: voice processing unavailable, capturing without echo cancellation")
            }
        }
        if capture == nil {
            let captureEngine = AVAudioEngine()
            var captureAggregate: AudioDeviceID?
            if realMic.id != defaultInput, let outputUID = defaultOutput.flatMap(AudioDevices.uid(of:)) {
                // The I/O unit takes one device for both directions: pair the real mic
                // with the default output in a private aggregate.
                if realMic.uid == outputUID {
                    Self.setDevice(realMic.id, on: captureEngine.inputNode)
                } else if let made = AudioDevices.makeAggregate(inputUID: realMic.uid, outputUID: outputUID) {
                    captureAggregate = made
                    Self.setDevice(made, on: captureEngine.inputNode)
                }
            }
            let input = captureEngine.inputNode
            let hardware = input.outputFormat(forBus: 0)
            guard hardware.sampleRate > 0, hardware.channelCount > 0 else {
                if let captureAggregate { AudioHardwareDestroyAggregateDevice(captureAggregate) }
                abandonBuild("That microphone isn't available right now.", generation: generation)
                return
            }
            let channels = Int(hardware.channelCount)
            let interleaved = hardware.isInterleaved && channels > 1
            let scratch = UnsafeMutablePointer<Float>.allocate(capacity: Self.ringCapacity)
            self.scratch = scratch
            // Takes the first channel of whatever the microphone delivers.
            let sink = AVAudioSinkNode { [weak self] _, frameCount, list -> OSStatus in
                self?.sinkCalls += 1
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
                guard let first = buffers.first, let samples = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
                let n = min(Int(frameCount), VoiceChanger.ringCapacity)
                if interleaved {
                    for i in 0..<n { scratch[i] = samples[i * channels] }
                    ring.write(scratch, count: n)
                } else {
                    ring.write(samples, count: n)
                }
                return noErr
            }
            captureEngine.attach(sink)
            captureEngine.connect(input, to: sink, format: hardware)
            captureEngine.mainMixerNode.outputVolume = 0   // this engine never plays anything
            capture = .engine(captureEngine, aggregate: captureAggregate)
            captureRate = hardware.sampleRate
        }
        guard let capture,
              let mono = AVAudioFormat(standardFormatWithSampleRate: captureRate, channels: 1),
              let stereo = AVAudioFormat(standardFormatWithSampleRate: captureRate, channels: 2) else {
            abandonBuild("No microphone found on this Mac.", generation: generation)
            return
        }
        let voiceProcessing = pendingVoiceProcessing != nil

        // ---- Playback engine ----
        let playEngine = AVAudioEngine()
        var playAggregate: AudioDeviceID?
        if let outputID, outputID != defaultOutput, let outputUID = AudioDevices.uid(of: outputID) {
            if inputs.contains(where: { $0.id == outputID }) || outputUID == AudioDevices.driverFeedUID {
                // Has an input side too (loopback devices, USB interfaces), or is the
                // driver's feed, which exists to be played into: usable as is.
                Self.setDevice(outputID, on: playEngine.outputNode)
            } else if let inputUID = defaultInput.flatMap(AudioDevices.uid(of:)),
                      let made = AudioDevices.makeAggregate(inputUID: inputUID, outputUID: outputUID) {
                playAggregate = made
                Self.setDevice(made, on: playEngine.outputNode)
            }
        }
        let dynamics = VoiceDynamics(sampleRate: captureRate)
        // Apps deliver about 20 ms at a time; a little is kept in hand so their sound doesn't break up.
        let appRing = VoiceRingBuffer(capacity: 16384, highWater: 9600, target: 2880)
        let appScratch = UnsafeMutablePointer<Float>.allocate(capacity: Self.ringCapacity)
        self.appRing = appRing
        self.appScratch = appScratch
        let source = AVAudioSourceNode(format: mono) { [weak self] _, _, frameCount, list -> OSStatus in
            self?.sourceCalls += 1
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard let first = buffers.first, let samples = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let n = Int(frameCount)
            ring.read(into: samples, count: n)
            // Mute, gate and boost are for the voice; the apps' sound joins after them.
            dynamics.process(samples, count: n)
            if n <= VoiceChanger.ringCapacity, appRing.available > 0 {
                appRing.read(into: appScratch, count: n)
                vDSP_vadd(samples, 1, appScratch, 1, samples, 1, vDSP_Length(n))
            }
            return noErr
        }
        let playback = Playback(engine: playEngine, source: source, dynamics: dynamics, stereo: stereo, aggregate: playAggregate)
        for node in [playback.source, playback.pitch, playback.distortion, playback.eq, playback.delay, playback.reverb, playback.wet, playback.player] as [AVAudioNode] {
            playEngine.attach(node)
        }
        playEngine.connect(playback.source, to: playback.pitch, format: mono)
        playEngine.connect(playback.pitch, to: playback.distortion, format: mono)
        playEngine.connect(playback.distortion, to: playback.eq, format: mono)
        playEngine.connect(playback.eq, to: playback.delay, format: mono)
        playEngine.connect(playback.delay, to: playback.reverb, format: mono)
        playEngine.connect(playback.reverb, to: playback.wet, format: stereo)
        playEngine.connect(playback.wet, to: playEngine.mainMixerNode, format: stereo)
        playEngine.connect(playback.player, to: playback.wet, format: stereo)
        playback.eq.bands[0].filterType = .highPass
        playback.eq.bands[1].filterType = .lowPass
        playback.wet.installTap(onBus: 0, bufferSize: 4096, format: stereo) { [weak self] buffer, _ in
            self?.tapCalls += 1
            self?.process(buffer)
        }

        self.capture = capture
        self.playback = playback
        apply(settings)
        watchConfiguration(of: playEngine, label: "playback")
        if case .engine(let engine, _) = capture { watchConfiguration(of: engine, label: "capture") }

        do {
            if case .engine(let engine, _) = capture {
                engine.prepare()
                try engine.start()
            }
            playEngine.prepare()
            try playEngine.start()
        } catch {
            abandonBuild("Microphone unavailable: \(error.localizedDescription)", generation: generation)
            return
        }
        activeRoute = (input: realMic.uid, output: outputID.flatMap(AudioDevices.uid(of:)),
                       defaultOutput: defaultOutput.flatMap(AudioDevices.uid(of:)), pinnedCapture: voiceProcessing)
        let micName = realMic.name
        publish(generation) { changer in
            changer.echoCancellationActive = voiceProcessing
            changer.inputName = micName
            changer.runningSampleRate = captureRate
            if !voiceProcessing { changer.didStart() }
        }
        if let vp = pendingVoiceProcessing {
            // The voice-processing unit needs a moment after the device is pinned, and its
            // input side occasionally never comes up; `start` waits, verifies and retries.
            vp.start { [weak self] ok in
                guard let self else { return }
                let current = self.playback?.engine === playEngine
                if Debug.enabled { debugLog("[debug] voice processing start completion:", ok, "current:", current) }
                guard current else { return }   // superseded
                if ok {
                    self.publish(generation) { $0.didStart() }
                } else {
                    // Silence is worse than an echo: carry on with the plain capture.
                    debugLog("[debug] voice changer: echo cancellation couldn't start on", micName, "- capturing without it")
                    self.buildChain(settings: settings, generation: generation, allowVoiceProcessing: false)
                }
            }
        }
        if Debug.enabled {
            debugLog("[debug] voice changer chain built in", Int((CACurrentMediaTime() - began) * 1000), "ms off the main thread:", micName, "→", outputID.flatMap(AudioDevices.name(of:)) ?? "default output",
                     "rate:", captureRate, "effect:", settings.effect.rawValue, "playthrough:", settings.playthrough,
                     "echo cancellation:", voiceProcessing)
            sinkCalls = 0; sourceCalls = 0; tapCalls = 0
            audioQueue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                debugLog("[debug] voice changer after 1.5 s: sink", self.sinkCalls, "source", self.sourceCalls, "tap", self.tapCalls,
                         "capture running:", self.capture?.isRunning ?? false, "playback running:", self.playback?.engine.isRunning ?? false)
            }
        }
    }

    /// Scratch space for de-interleaving in the sink; lives as long as the capture engine.
    private var scratch: UnsafeMutablePointer<Float>? {
        didSet { oldValue?.deallocate() }
    }

    private static func setDevice(_ id: AudioDeviceID, on node: AVAudioIONode) {
        guard let unit = node.audioUnit else { return }
        var device = id
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        if status != noErr { debugLog("[debug] voice changer: couldn't select device", id, "status", status) }
    }

    // MARK: Parameters

    /// Pushes the current effect, fine-tuning and playthrough volume into the nodes.
    private func applyParameters() {
        let settings = self.settings
        audioQueue.async { [weak self] in self?.apply(settings) }
    }

    /// Audio queue.
    private func apply(_ settings: MicSettings) {
        guard let chain = playback else { return }
        let p = settings.effect.params
        let amount = Float(settings.amount / 100)
        let cents = p.pitch * amount + Float(settings.pitch) * 100
        chain.pitch.pitch = cents
        chain.pitch.bypass = abs(cents) < 1

        chain.dynamics.configure(settings.dynamics)
        chain.player.volume = Self.mediaGain(settings)
        if let preset = p.distortionPreset, p.distortionMix * amount > 0.5 {
            chain.distortion.loadFactoryPreset(preset)
            chain.distortion.preGain = p.distortionPreGain
            chain.distortion.wetDryMix = p.distortionMix * amount
            chain.distortion.bypass = false
        } else {
            chain.distortion.bypass = true
        }

        let delayMix = p.delayMix * amount
        chain.delay.delayTime = p.delayTime
        chain.delay.feedback = p.delayFeedback * amount
        chain.delay.lowPassCutoff = p.delayLowPass
        chain.delay.wetDryMix = delayMix
        chain.delay.bypass = delayMix < 0.5

        let reverbMix = p.reverbMix * amount
        chain.reverb.loadFactoryPreset(p.reverbPreset)
        chain.reverb.wetDryMix = reverbMix
        chain.reverb.bypass = reverbMix < 0.5

        let high = chain.eq.bands[0]
        high.frequency = p.highPass ?? 20
        high.bypass = p.highPass == nil || amount < 0.05
        let low = chain.eq.bands[1]
        low.frequency = p.lowPass ?? 20000
        low.bypass = p.lowPass == nil || amount < 0.05

        chain.engine.mainMixerNode.outputVolume = Self.outputVolume(settings)
        syncMonitor(settings)
        appliedSettings = settings
        syncAppCapture(settings)
    }

    // MARK: Sound from other apps

    /// Starts, restarts or stops listening to the ticked apps so it matches `settings`.
    /// Audio queue. A problem here (no Screen Recording access) never stops the voice.
    private func syncAppCapture(_ settings: MicSettings, force: Bool = false) {
        guard playback != nil, let appRing else { return stopAppCapture() }
        let wanted = settings.convertedApps.sorted()
        guard force || wanted != capturedApps else { return }
        stopAppCapture()
        capturedApps = wanted
        guard !wanted.isEmpty else {
            DispatchQueue.main.async { [weak self] in self?.appSoundProblem = nil }
            return
        }
        let capture = SystemAudioCapture(ring: appRing, bundleIDs: wanted)
        appCapture = capture
        capture.onStop = { [weak self] in
            // The system ends the stream on sleep and on some display changes.
            self?.audioQueue.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.appCapture === capture else { return }
                self.syncAppCapture(self.appliedSettings, force: true)
            }
        }
        capture.start { [weak self] problem in
            if let problem { debugLog("[debug] app sound:", problem) }
            DispatchQueue.main.async { [weak self] in self?.appSoundProblem = problem }
        }
        debugLog("[debug] app sound: listening to", wanted)
    }

    private func stopAppCapture() {
        appCapture?.stop()
        appCapture = nil
        capturedApps = nil
    }

    // MARK: Hearing it yourself

    /// Whether a copy of the voice should also play on the system's output: only while
    /// the chain itself plays into the microphone other apps read, and Play Through is on.
    static func monitorWanted(_ settings: MicSettings) -> Bool {
        settings.useAsMicrophone && settings.playthrough
    }

    /// The device a copy of the call's sound can be read from: the microphone other apps
    /// read. The driver's feed is output-only, so its microphone side is read; a
    /// loopback device (BlackHole) is its own microphone.
    static func monitorSourceUID(outputDeviceUID: String?) -> String? {
        guard let uid = outputDeviceUID else { return nil }
        return uid == AudioDevices.driverFeedUID ? AudioDevices.driverMicrophoneUID : uid
    }

    /// Audio queue.
    private func syncMonitor(_ settings: MicSettings) {
        guard let chain = playback, Self.monitorWanted(settings) else { return stopMonitor() }
        if monitor == nil { startMonitor(settings: settings, sampleRate: chain.stereo.sampleRate) }
        monitor?.engine.mainMixerNode.outputVolume = Float(settings.volume / 100)
    }

    /// Audio queue: the system's output moved (headphones connected): follow it.
    private func refreshMonitor() {
        guard let monitor else { return }
        let output = AudioDevices.defaultDevice(input: false).flatMap(AudioDevices.uid(of:))
        if monitor.aggregate != nil, output != monitor.outputUID {
            stopMonitor()
            syncMonitor(appliedSettings)
        } else if !monitor.engine.isRunning {
            do { try monitor.engine.start() } catch { stopMonitor() }
        }
    }

    private func startMonitor(settings: MicSettings, sampleRate: Double) {
        let made = makeDirectMonitor(settings) ?? makeTapMonitor(sampleRate: sampleRate)
        guard let made else { return }
        monitor = made
        let engine = made.engine
        // The engine stops itself when the output device changes (headphones plugged in).
        monitorObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.audioQueue.async { [weak self] in
                guard let self, self.monitor?.engine === engine else { return }
                self.refreshMonitor()
            }
        }
    }

    /// One engine that reads the microphone other apps read and plays it on the system's
    /// output, a few hundredths of a second behind: what you hear is what the call gets.
    private func makeDirectMonitor(_ settings: MicSettings) -> Monitor? {
        guard let sourceUID = Self.monitorSourceUID(outputDeviceUID: settings.outputDeviceUID),
              let outputUID = AudioDevices.defaultDevice(input: false).flatMap(AudioDevices.uid(of:)),
              sourceUID != outputUID, outputUID != settings.outputDeviceUID,
              let aggregate = AudioDevices.makeAggregate(inputUID: sourceUID, outputUID: outputUID, tag: "monitor") else { return nil }
        let engine = AVAudioEngine()
        Self.setDevice(aggregate, on: engine.inputNode)
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            AudioHardwareDestroyAggregateDevice(aggregate)
            return nil
        }
        engine.connect(engine.inputNode, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = Float(settings.volume / 100)
        do { try engine.start() } catch {
            debugLog("[debug] voice changer: direct monitor couldn't start:", error.localizedDescription)
            AudioHardwareDestroyAggregateDevice(aggregate)
            return nil
        }
        debugLog("[debug] voice changer: monitor started, reading the call's microphone directly, format", format)
        return Monitor(engine: engine, ring: nil, aggregate: aggregate, outputUID: outputUID)
    }

    /// The fallback: a copy from the meter's tap, which hands over about a tenth of a
    /// second at a time, so it is that much behind the voice.
    private func makeTapMonitor(sampleRate: Double) -> Monitor? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return nil }
        let ring = VoiceRingBuffer(capacity: 24000, highWater: 14400, target: 4800)
        let engine = AVAudioEngine()
        let source = AVAudioSourceNode(format: format) { _, _, frameCount, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard let first = buffers.first, let samples = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            ring.read(into: samples, count: Int(frameCount))
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        do { try engine.start() } catch {
            debugLog("[debug] voice changer: monitor couldn't start:", error.localizedDescription)
            return nil
        }
        fileLock.lock()
        monitorRing = ring
        fileLock.unlock()
        debugLog("[debug] voice changer: monitor on the system output started (from the tap)")
        return Monitor(engine: engine, ring: ring, aggregate: nil, outputUID: nil)
    }

    private func stopMonitor() {
        guard let monitor else { return }
        fileLock.lock()
        monitorRing = nil
        fileLock.unlock()
        if let monitorObserver { NotificationCenter.default.removeObserver(monitorObserver) }
        monitorObserver = nil
        monitor.engine.stop()
        if let aggregate = monitor.aggregate { AudioHardwareDestroyAggregateDevice(aggregate) }
        self.monitor = nil
    }

    /// How loud the chain plays into its output device. Play Through is what lets you
    /// hear yourself; "Use as Mic" needs the output whether or not that is on, because
    /// the output is the microphone other apps read. Switching Play Through off while it
    /// was on used to silence the call.
    static func outputVolume(_ settings: MicSettings) -> Float {
        guard settings.playthrough || settings.useAsMicrophone else { return 0 }
        // The playback volume is for your own ears; a call gets the voice at full level.
        return settings.useAsMicrophone ? 1 : Float(settings.volume / 100)
    }

    // MARK: Sounds, music and videos

    /// How loud a file is mixed into the voice. Mute is for the microphone only: sounds
    /// keep playing while you are muted.
    static func mediaGain(_ settings: MicSettings) -> Float {
        Float(min(100, max(0, settings.mediaVolume)) / 100)
    }

    /// Plays a file into the voice, after the effects, so it reaches whatever the voice
    /// reaches: the call while "Use as Mic" is on, the speakers with Play Through, and a
    /// recording. Replaces whatever was playing.
    func playMedia(_ url: URL) {
        guard state == .running else {
            onMediaError?("The microphone isn't running yet, so there is nothing to play the sound into.")
            return
        }
        mediaToken += 1
        let token = mediaToken
        let settings = self.settings
        nowPlaying = url
        mediaQueue.async { [weak self] in
            // Off the audio queue: a video's sound track is exported first, which takes a while.
            let opened = Result { try MediaSource.open(url) }
            self?.audioQueue.async { [weak self] in
                guard let self else { return }
                switch opened {
                case .success(let source): self.startPlayer(source, token: token, settings: settings)
                case .failure(let error): self.mediaEnded(token, error: error.localizedDescription)
                }
            }
        }
    }

    func stopMedia() {
        mediaToken += 1
        nowPlaying = nil
        audioQueue.async { [weak self] in
            self?.playback?.player.stop()
            self?.mediaSource = nil
        }
    }

    /// Audio queue.
    private func startPlayer(_ source: MediaSource, token: Int, settings: MicSettings) {
        guard let chain = playback, chain.engine.isRunning else {
            mediaEnded(token, error: "The microphone stopped before the sound could play.")
            return
        }
        chain.player.stop()
        // The player doesn't convert sample rates or channel counts; the mixer it feeds
        // does, so it is connected again in each file's own format.
        chain.engine.disconnectNodeOutput(chain.player)
        chain.engine.connect(chain.player, to: chain.wet, format: source.file.processingFormat)
        mediaSource = source
        chain.player.volume = Self.mediaGain(settings)
        chain.player.scheduleFile(source.file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            self?.mediaEnded(token, error: nil)
        }
        chain.player.play()
        debugLog("[debug] voice changer: playing", source.file.url.lastPathComponent, "format", source.file.processingFormat)
    }

    /// From any thread: the file finished, was replaced, or failed.
    private func mediaEnded(_ token: Int, error: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.mediaToken == token else { return }
            self.nowPlaying = nil
            if let error { self.onMediaError?(error) }
        }
    }

    // MARK: Audio thread

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData else { return }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        fileLock.lock()
        if let file {
            do { try file.write(from: buffer) } catch { debugLog("[debug] voice recording write failed:", error) }
        }
        let monitorRing = self.monitorRing
        fileLock.unlock()
        if let monitorRing {
            if monitorMix.count < n { monitorMix = [Float](repeating: 0, count: n) }
            let channels = (0 ..< Int(buffer.format.channelCount)).map { UnsafeBufferPointer(start: data[$0], count: n) }
            SystemAudioCapture.mixToMono(channels, interleaved: false, channels: channels.count, frames: n, into: &monitorMix)
            monitorMix.withUnsafeBufferPointer { monitorRing.write($0.baseAddress!, count: n) }
        }
        // Nobody is looking at the meter while the voice only feeds a call.
        guard meteringWanted || Debug.enabled else { return }
        var rms: Float = 0
        var maxAbs: Float = 0
        vDSP_rmsqv(data[0], 1, &rms, vDSP_Length(n))
        vDSP_maxmgv(data[0], 1, &maxAbs, vDSP_Length(n))
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if !self.loggedFirstBuffer, Debug.enabled {
                self.loggedFirstBuffer = true
                debugLog("[debug] voice changer first buffer:", n, "frames, rms", rms, "peak", maxAbs)
            }
            self.onLevel?(rms, maxAbs)
        }
    }

    // MARK: Recording

    /// Starts writing the processed voice to a new .m4a in `directory`.
    func startRecording(into directory: URL) -> Error? {
        guard state == .running, let sampleRate = runningSampleRate else {
            return NSError(domain: "NotchOrbit", code: 1,
                           userInfo: [NSLocalizedDescriptionKey: "The microphone isn't running yet"])
        }
        guard !isRecording else { return nil }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            let url = directory.appendingPathComponent("NotchOrbit Voice \(formatter.string(from: Date())).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ]
            let newFile = try AVAudioFile(forWriting: url, settings: settings)
            fileLock.lock()
            file = newFile
            fileURL = url
            fileLock.unlock()
            recordingStartedAt = Date()
            isRecording = true
            return nil
        } catch {
            return error
        }
    }

    /// Stops the recording and returns the file it was written to.
    @discardableResult
    func finishRecording() -> URL? {
        fileLock.lock()
        let url = fileURL
        file = nil        // closing the AVAudioFile flushes it
        fileURL = nil
        fileLock.unlock()
        if isRecording {
            isRecording = false
            recordingStartedAt = nil
        }
        return url
    }
}

// MARK: - Voice-processing capture

/// Apple's VoiceProcessingIO audio unit driven directly: echo cancellation, noise
/// suppression and gain control on the system default microphone, with the system
/// default output as the echo reference (it cancels audio played by *other* processes
/// too, which is what a call needs). Input frames are rendered in the unit's input
/// callback and written to the ring buffer; the output renders silence.
///
/// AVAudioEngine's `setVoiceProcessingEnabled` wraps the same unit but, on this
/// hardware, exposes the raw multi-channel mic stream and then fails to initialise the
/// output; the bare unit with explicit mono client formats works.
final class VoiceProcessingCapture {
    static let sampleRate: Double = 48000
    /// Time the unit gets after the input device is pinned before it is initialised;
    /// without it the input side races the device switch and never starts.
    private static let settleDelay: TimeInterval = 0.6
    private static let startAttempts = 3

    private var unit: AudioUnit?
    private let ring: VoiceRingBuffer
    private let counter: () -> Void
    private let inputDevice: AudioDeviceID?
    /// Everything but the realtime callback runs here (the voice changer's audio queue):
    /// initialising the unit loads its noise model and can take a noticeable moment.
    private let queue: DispatchQueue
    private let scratch: UnsafeMutablePointer<Float>
    private let scratchCapacity = 8192
    private var inputCallbacks = 0
    private(set) var isRunning = false
    private var cancelled = false

    /// Creates the unit and pins its input device. Configuration and start happen in `start`.
    init?(ring: VoiceRingBuffer, inputDevice: AudioDeviceID?, queue: DispatchQueue, counter: @escaping () -> Void) {
        self.ring = ring
        self.counter = counter
        self.inputDevice = inputDevice
        self.queue = queue
        scratch = .allocate(capacity: scratchCapacity)
        guard let unit = Self.makeUnit(inputDevice: inputDevice) else { scratch.deallocate(); return nil }
        self.unit = unit
    }

    deinit {
        stop()
        if let unit { AudioComponentInstanceDispose(unit) }
        scratch.deallocate()
    }

    private static func makeUnit(inputDevice: AudioDeviceID?) -> AudioUnit? {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
                                                    componentSubType: kAudioUnitSubType_VoiceProcessingIO,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple,
                                                    componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &description) else { return nil }
        var instance: AudioUnit?
        guard AudioComponentInstanceNew(component, &instance) == noErr, let unit = instance else { return nil }
        var enabled: UInt32 = 1
        let size = UInt32(MemoryLayout<UInt32>.size)
        var steps: [(String, OSStatus)] = [
            ("enable input", AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &enabled, size)),
            ("enable output", AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &enabled, size)),
        ]
        if #available(macOS 14.0, *) {
            // By default the unit turns everything else the Mac plays down while it runs,
            // which would be the call itself. Ask for the least ducking it offers.
            var ducking = AUVoiceIOOtherAudioDuckingConfiguration(mEnableAdvancedDucking: false, mDuckingLevel: .min)
            let status = AudioUnitSetProperty(unit, kAUVoiceIOProperty_OtherAudioDuckingConfiguration, kAudioUnitScope_Global, 0,
                                              &ducking, UInt32(MemoryLayout<AUVoiceIOOtherAudioDuckingConfiguration>.size))
            if status != noErr { debugLog("[debug] voice processing: couldn't lower ducking, status \(status)") }
        }
        if let inputDevice {
            var device = inputDevice
            // The unit keeps separate devices per scope: global = output (echo reference,
            // left on the system default), input scope element 1 = the microphone.
            steps.append(("pin input device", AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Input, 1,
                                                                   &device, UInt32(MemoryLayout<AudioDeviceID>.size))))
        }
        if let failed = steps.first(where: { $0.1 != noErr }) {
            debugLog("[debug] voice processing: \(failed.0) failed, status \(failed.1)")
            AudioComponentInstanceDispose(unit)
            return nil
        }
        return unit
    }

    /// Formats, callbacks and initialisation; done after the settle delay.
    private func configure(_ unit: AudioUnit) -> Bool {
        var format = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let me = Unmanaged.passUnretained(self).toOpaque()
        var inputCallback = AURenderCallbackStruct(inputProc: { refCon, flags, timestamp, bus, frames, _ -> OSStatus in
            Unmanaged<VoiceProcessingCapture>.fromOpaque(refCon).takeUnretainedValue().render(flags: flags, timestamp: timestamp, bus: bus, frames: frames)
        }, inputProcRefCon: me)
        var renderCallback = AURenderCallbackStruct(inputProc: { _, flags, _, _, _, list -> OSStatus in
            if let list { for buffer in UnsafeMutableAudioBufferListPointer(list) { memset(buffer.mData, 0, Int(buffer.mDataByteSize)) } }
            flags.pointee.insert(.unitRenderAction_OutputIsSilence)
            return noErr
        }, inputProcRefCon: nil)
        let callbackSize = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        let steps: [(String, OSStatus)] = [
            ("input format", AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &format, formatSize)),
            ("output format", AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, formatSize)),
            ("input callback", AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &inputCallback, callbackSize)),
            ("render callback", AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &renderCallback, callbackSize)),
            ("initialize", AudioUnitInitialize(unit)),
        ]
        if let failed = steps.first(where: { $0.1 != noErr }) {
            debugLog("[debug] voice processing: \(failed.0) failed, status \(failed.1)")
            return false
        }
        return true
    }

    /// Waits for the device to settle, starts, and checks that input frames actually
    /// arrive; if they don't, the unit is rebuilt and tried again. `completion` gets the
    /// final outcome on `queue`.
    func start(completion: @escaping (Bool) -> Void) {
        attempt(1, completion: completion)
    }

    private func attempt(_ number: Int, completion: @escaping (Bool) -> Void) {
        guard !cancelled, let unit else { return completion(false) }
        if Debug.enabled { debugLog("[debug] voice processing attempt", number, "pinned:", inputDevice as Any) }
        queue.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            guard let self, !self.cancelled, self.unit == unit else {
                if Debug.enabled { debugLog("[debug] voice processing attempt", number, "abandoned (cancelled:", self?.cancelled as Any, ")") }
                return completion(false)
            }
            guard self.configure(unit), AudioOutputUnitStart(unit) == noErr else { return self.retry(number, completion: completion) }
            self.isRunning = true
            self.inputCallbacks = 0
            self.queue.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, !self.cancelled, self.unit == unit else { return completion(false) }
                if self.inputCallbacks > 0 {
                    completion(true)
                } else {
                    debugLog("[debug] voice processing: no input after start (attempt \(number))")
                    self.retry(number, completion: completion)
                }
            }
        }
    }

    private func retry(_ number: Int, completion: @escaping (Bool) -> Void) {
        stop()
        if let unit { AudioComponentInstanceDispose(unit) }
        unit = nil
        guard number < Self.startAttempts, let fresh = Self.makeUnit(inputDevice: inputDevice) else { return completion(false) }
        unit = fresh
        attempt(number + 1, completion: completion)
    }

    func stop() {
        cancelled = true
        guard let unit, isRunning else { return }
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        isRunning = false
    }

    /// Input callback (realtime thread): pull the processed mic frames and queue them.
    private func render(flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, timestamp: UnsafePointer<AudioTimeStamp>,
                        bus: UInt32, frames: UInt32) -> OSStatus {
        guard let unit else { return noErr }
        let n = min(Int(frames), scratchCapacity)
        let buffer = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * MemoryLayout<Float>.size), mData: UnsafeMutableRawPointer(scratch))
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
        let status = AudioUnitRender(unit, flags, timestamp, bus, UInt32(n), &list)
        inputCallbacks += 1
        counter()
        if status == noErr { ring.write(scratch, count: n) }
        return status
    }
}

// MARK: - Virtual microphone

/// Turns the changed voice into a microphone for other apps (FaceTime, Teams, Zoom,
/// Slack…): the playback engine renders into a loopback driver such as BlackHole, a
/// system-wide "Notch Orbit Mic" device is published around it, and that device is
/// made the system default input (FaceTime can only use the system default; apps with
/// their own picker list it by name or offer "same as system"). NotchOrbit keeps
/// capturing the real microphone explicitly, so the loopback device never feeds back.
enum VirtualMicrophone {
    enum Failure: LocalizedError {
        case noLoopbackDevice, noMicrophone, couldNotPublish, couldNotSwitch

        var errorDescription: String? {
            switch self {
            case .noLoopbackDevice:
                return "Needs a virtual audio device. Install BlackHole from Settings › Microphone."
            case .noMicrophone:
                return "No real microphone to listen to."
            case .couldNotPublish:
                return "macOS wouldn't create the “\(AudioDevices.virtualMicrophoneName)” device."
            case .couldNotSwitch:
                return "macOS wouldn't change the default microphone."
            }
        }
    }

    static var isOn: Bool { SettingsStore.shared.settings.stats.mic.useAsMicrophone }

    /// The device other apps pick as the microphone: the published "NotchOrbit
    /// Microphone" while the feature is on, otherwise the loopback driver it would wrap.
    static var device: AudioDeviceInfo? { AudioDevices.driverMicrophone() ?? AudioDevices.virtualMicrophone() ?? AudioDevices.loopbackDevice() }

    /// The microphone other apps read and the output NotchOrbit plays into to feed it.
    struct Target {
        let microphone: AudioDeviceInfo
        let feedUID: String
    }

    /// Which pair to use: the driver's own when it is installed (given by its microphone
    /// being listed and its hidden feed resolving), else the published aggregate around
    /// a loopback device.
    static func prefersDriver(driverMicrophoneListed: Bool, feedResolves: Bool) -> Bool {
        driverMicrophoneListed && feedResolves
    }

    private static func driverTarget() -> Target? {
        guard let microphone = AudioDevices.driverMicrophone(),
              prefersDriver(driverMicrophoneListed: true, feedResolves: AudioDevices.device(forUID: AudioDevices.driverFeedUID) != nil) else { return nil }
        // An aggregate left from before the driver was installed would be a second entry.
        AudioDevices.unpublishVirtualMicrophone()
        return Target(microphone: microphone, feedUID: AudioDevices.driverFeedUID)
    }

    private static func target() throws -> Target {
        if let driver = driverTarget() { return driver }
        guard let loopback = AudioDevices.loopbackDevice() else { throw Failure.noLoopbackDevice }
        guard let published = AudioDevices.publishVirtualMicrophone(wrapping: loopback) else { throw Failure.couldNotPublish }
        return Target(microphone: published, feedUID: loopback.uid)
    }

    /// What the user has to do in the other app once this is on.
    static func instructions(deviceName: String) -> String {
        "In Teams, Zoom, Slack… pick “\(deviceName)” (or “Same as system”) as the microphone. WhatsApp does not list it."
    }

    /// Routes the changed voice into the loopback driver, publishes the NotchOrbit
    /// Microphone device around it, makes that the system microphone and keeps the
    /// engine running.
    static func enable() throws {
        let store = SettingsStore.shared
        var mic = store.settings.stats.mic
        let inputs = AudioDevices.inputs()
        let currentDefault = AudioDevices.defaultDevice(input: true).flatMap { id in inputs.first { $0.id == id } }
        guard let realMic = VoiceChanger.realMicrophone(settings: mic, inputs: inputs) else { throw Failure.noMicrophone }
        let target = try target()
        let published = target.microphone
        if let currentDefault, !AudioDevices.isLoopback(currentDefault) { mic.restoreInputDeviceUID = currentDefault.uid }
        if mic.restoreInputDeviceUID == nil { mic.restoreInputDeviceUID = realMic.uid }
        if currentDefault?.id != published.id {
            guard AudioDevices.setDefaultDevice(published.id, input: true) else { throw Failure.couldNotSwitch }
        }
        mic.outputDeviceUID = target.feedUID
        mic.useAsMicrophone = true
        mic.loopbackWasUsed = true
        store.settings.stats.mic = mic
        VoiceChanger.shared.startInBackground()
    }

    /// Puts the real microphone back as the system default and stops routing into the
    /// loopback device.
    static func disable() {
        let store = SettingsStore.shared
        var mic = store.settings.stats.mic
        restoreDefaultInput(mic)
        AudioDevices.unpublishVirtualMicrophone()
        mic.useAsMicrophone = false
        mic.playthrough = false
        mic.restoreInputDeviceUID = nil
        if mic.outputDeviceUID.map({ uid in uid == AudioDevices.driverFeedUID || AudioDevices.outputs().first { $0.uid == uid }.map(AudioDevices.isLoopback) ?? false }) ?? false {
            mic.outputDeviceUID = nil
        }
        store.settings.stats.mic = mic
    }

    /// If macOS (or the user) moved the system input off the loopback device while the
    /// feature is on, put the loopback device back. Returns the UID of the real
    /// microphone the input had moved to, for the caller to remember (on the main
    /// thread). Only talks to CoreAudio, so it can run off the main thread.
    static func reassert() -> String? {
        guard let published = (try? target())?.microphone else { return nil }
        let inputs = AudioDevices.inputs()
        guard let current = AudioDevices.defaultDevice(input: true).flatMap({ id in inputs.first { $0.id == id } }),
              current.id != published.id else { return nil }
        AudioDevices.setDefaultDevice(published.id, input: true)
        debugLog("[debug] virtual microphone: system input moved to", current.name, "→ back to", published.name)
        return AudioDevices.isLoopback(current) ? nil : current.uid
    }

    /// At launch: if the feature was left on, make the loopback device the system mic
    /// again and start listening, so calls work without opening the panel.
    static func resumeAtLaunch() {
        // A mute left on would make the next call silent with nothing on screen to say why.
        if SettingsStore.shared.settings.stats.mic.muted { SettingsStore.shared.settings.stats.mic.muted = false }
        let mic = SettingsStore.shared.settings.stats.mic
        if mic.useAsMicrophone {
            do { try enable() } catch {
                debugLog("[debug] virtual microphone couldn't resume:", error.localizedDescription)
                SettingsStore.shared.settings.stats.mic.useAsMicrophone = false
                restoreDefaultInput(SettingsStore.shared.settings.stats.mic)
            }
        } else if mic.loopbackWasUsed {
            // Not in use, but it has been: never leave the system mic on a loopback device
            // (a crash while it was on), and don't leave a silent Notch Orbit Mic in
            // other apps' pickers. Anyone who never used the feature skips this, so the
            // audio HAL isn't loaded at launch.
            restoreDefaultInput(mic)
            AudioDevices.unpublishVirtualMicrophone()
        }
    }

    /// At quit: give the real microphone back to the system (the feature stays enabled
    /// in settings and resumes at the next launch).
    static func restoreForQuit() {
        let mic = SettingsStore.shared.settings.stats.mic
        guard mic.useAsMicrophone || mic.loopbackWasUsed else { return }
        restoreDefaultInput(mic)
        AudioDevices.unpublishVirtualMicrophone()
    }

    /// If the system default input is a loopback device, put a real microphone back.
    static func restoreDefaultInput(_ mic: MicSettings) {
        let inputs = AudioDevices.inputs()
        let current = AudioDevices.defaultDevice(input: true).flatMap { id in inputs.first { $0.id == id } }
        guard current.map(AudioDevices.isLoopback) ?? false else { return }
        guard let target = VoiceChanger.realMicrophone(settings: mic, inputs: inputs) else { return }
        AudioDevices.setDefaultDevice(target.id, input: true)
        debugLog("[debug] virtual microphone: system input was", current?.name ?? "?", "→ set back to", target.name)
    }
}
