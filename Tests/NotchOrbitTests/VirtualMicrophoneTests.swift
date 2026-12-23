import XCTest
@testable import NotchOrbit

final class VirtualMicrophoneTests: XCTestCase {
    func testOtherAppsSeeTheMicrophoneAsNotchOrbitMic() {
        XCTAssertEqual(AudioDevices.virtualMicrophoneName, "Notch Orbit Mic")
    }

    func testADeviceLeftUnderTheOldNameIsReplaced() {
        XCTAssertTrue(AudioDevices.isCurrentVirtualMicrophone(name: "Notch Orbit Mic"))
        XCTAssertFalse(AudioDevices.isCurrentVirtualMicrophone(name: "NotchOrbit Microphone"))
        XCTAssertFalse(AudioDevices.isCurrentVirtualMicrophone(name: ""))
    }

    /// NotchOrbit must never listen to its own driver's microphone: that is its own output.
    func testTheDriverMicrophoneCountsAsALoopback() {
        XCTAssertTrue(AudioDevices.isLoopback(AudioDeviceInfo(id: 3, uid: AudioDevices.driverMicrophoneUID, name: "Notch Orbit Mic")))
    }

    func testTheDriverIsUsedOnlyWhenBothOfItsDevicesAreThere() {
        XCTAssertTrue(VirtualMicrophone.prefersDriver(driverMicrophoneListed: true, feedResolves: true))
        XCTAssertFalse(VirtualMicrophone.prefersDriver(driverMicrophoneListed: true, feedResolves: false))
        XCTAssertFalse(VirtualMicrophone.prefersDriver(driverMicrophoneListed: false, feedResolves: true))
    }

    func testTheHiddenFeedIsOnlyLookedUpForItsOwnUID() {
        let speakers = AudioDeviceInfo(id: 7, uid: "BuiltInSpeakerDevice", name: "MacBook Pro Speakers")
        XCTAssertEqual(AudioDevices.outputDevice(forUID: "BuiltInSpeakerDevice", in: [speakers]), 7)
        XCTAssertNil(AudioDevices.outputDevice(forUID: "gone", in: [speakers]))
    }

    func testAnUnknownUIDResolvesToNoDevice() {
        XCTAssertNil(AudioDevices.device(forUID: "com.talha.NotchOrbit.tests.no-such-device"))
    }

    /// With Play Through off the chain used to play at volume 0, so "Use as Mic" sent
    /// silence to every call.
    func testUseAsMicSendsTheVoiceWhetherOrNotPlayThroughIsOn() {
        var mic = MicSettings()
        mic.volume = 40
        XCTAssertEqual(VoiceChanger.outputVolume(mic), 0)          // nothing wants the output
        mic.playthrough = true
        XCTAssertEqual(VoiceChanger.outputVolume(mic), 0.4)        // your own ears: the playback volume
        mic.playthrough = false
        mic.useAsMicrophone = true
        XCTAssertEqual(VoiceChanger.outputVolume(mic), 1)          // a call: full level
        mic.playthrough = true
        XCTAssertEqual(VoiceChanger.outputVolume(mic), 1)
    }

    /// While the voice goes into a call nobody at this Mac could hear it. Play Through
    /// now plays a copy on the system output in that case.
    func testPlayThroughDuringUseAsMicPlaysACopyOnTheSystemOutput() {
        var mic = MicSettings()
        mic.playthrough = true
        XCTAssertFalse(VoiceChanger.monitorWanted(mic))   // the chain itself already plays on the output
        mic.useAsMicrophone = true
        XCTAssertTrue(VoiceChanger.monitorWanted(mic))
        mic.playthrough = false
        XCTAssertFalse(VoiceChanger.monitorWanted(mic))
    }

    func testThePublishedDeviceCountsAsALoopbackWhateverItsName() {
        let published = AudioDeviceInfo(id: 1, uid: AudioDevices.virtualMicrophoneUID, name: "anything")
        XCTAssertTrue(AudioDevices.isLoopback(published))
        XCTAssertFalse(AudioDevices.isLoopback(AudioDeviceInfo(id: 2, uid: "BuiltInMicrophoneDevice", name: "MacBook Pro Microphone")))
    }
}
