import XCTest
import CoreAudio
@testable import NotchOrbit

final class FallbackMicrophoneTests: XCTestCase {
    private let iphone = AudioDeviceInfo(id: 1, uid: "iphone", name: "iPhone Microphone")
    private let builtIn = AudioDeviceInfo(id: 2, uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone")
    private let usb = AudioDeviceInfo(id: 3, uid: "usb", name: "USB Mic")
    private let teams = AudioDeviceInfo(id: 4, uid: "teams", name: "Microsoft Teams Audio")

    private func transport(_ device: AudioDeviceInfo) -> UInt32 {
        switch device.uid {
        case "iphone": return kAudioDeviceTransportTypeContinuityCaptureWireless
        case "BuiltInMicrophoneDevice": return kAudioDeviceTransportTypeBuiltIn
        case "usb": return kAudioDeviceTransportTypeUSB
        default: return kAudioDeviceTransportTypeVirtual
        }
    }

    /// With the chosen headset gone, the first device in the list was used. That was an
    /// iPhone Continuity microphone, which delivered silence, so calls heard nothing.
    func testTheBuiltInMicrophoneIsPreferredToAnIPhoneListedBeforeIt() {
        XCTAssertEqual(AudioDevices.fallbackMicrophone([iphone, builtIn], transport: transport), builtIn)
    }

    func testAnIPhoneIsStillUsedWhenItIsTheOnlyRealMicrophone() {
        XCTAssertEqual(AudioDevices.fallbackMicrophone([teams, iphone], transport: transport), iphone)
    }

    func testOtherRealMicrophonesComeBetweenAndKeepTheirOrder() {
        XCTAssertEqual(AudioDevices.fallbackMicrophone([teams, iphone, usb], transport: transport), usb)
        let second = AudioDeviceInfo(id: 9, uid: "usb", name: "Second USB Mic")
        XCTAssertEqual(AudioDevices.fallbackMicrophone([usb, second], transport: transport), usb)
        XCTAssertNil(AudioDevices.fallbackMicrophone([], transport: transport))
    }
}

final class MacSoundTests: XCTestCase {
    private func mix(_ buffers: [[Float]], interleaved: Bool, channels: Int, frames: Int) -> [Float] {
        var mono = [Float](repeating: 9, count: frames + 2)
        let copies = buffers.map { UnsafeMutableBufferPointer<Float>.allocate(capacity: $0.count) }
        defer { copies.forEach { $0.deallocate() } }
        for (copy, source) in zip(copies, buffers) { _ = copy.initialize(from: source) }
        SystemAudioCapture.mixToMono(copies.map { UnsafeBufferPointer($0) }, interleaved: interleaved, channels: channels, frames: frames, into: &mono)
        return Array(mono.prefix(frames))
    }

    func testInterleavedStereoIsAveragedIntoMono() {
        XCTAssertEqual(mix([[1, 0, 0.5, 0.5, -1, 1]], interleaved: true, channels: 2, frames: 3), [0.5, 0.5, 0])
    }

    func testSeparateChannelBuffersAreAveragedIntoMono() {
        XCTAssertEqual(mix([[1, 0.5, -1], [0, 0.5, 1]], interleaved: false, channels: 2, frames: 3), [0.5, 0.5, 0])
    }

    func testMonoPassesThroughAndAShortBufferIsLeftOut() {
        XCTAssertEqual(mix([[0.25, -0.5]], interleaved: false, channels: 1, frames: 2), [0.25, -0.5])
        XCTAssertEqual(mix([[0.25]], interleaved: true, channels: 2, frames: 2), [0, 0])
    }

    func testNoAppIsConvertedUntilOneIsTicked() {
        XCTAssertEqual(MicSettings().convertedApps, [])
    }

    func testTheListShowsRunningAppsByNameThenTickedOnesThatAreNotRunning() {
        let rows = AppChoice.list(running: [(id: "com.google.Chrome", name: "Google Chrome"), (id: "com.apple.Safari", name: "Safari"),
                                            (id: "com.apple.Music", name: "Music"), (id: "com.apple.Safari", name: "Safari")],
                                  selected: ["com.apple.Music", "org.videolan.vlc"])
        XCTAssertEqual(rows.map(\.name), ["Google Chrome", "Music", "Safari", "vlc"])
        XCTAssertEqual(rows.map(\.isRunning), [true, true, true, false])
    }

    func testTickingAnAppAddsItAndTickingAgainRemovesIt() {
        XCTAssertEqual(AppChoice.toggled("a", in: []), ["a"])
        XCTAssertEqual(AppChoice.toggled("b", in: ["a"]), ["a", "b"])
        XCTAssertEqual(AppChoice.toggled("a", in: ["a", "b"]), ["b"])
    }
}
