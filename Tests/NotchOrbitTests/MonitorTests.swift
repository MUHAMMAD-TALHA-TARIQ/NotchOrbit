import XCTest
@testable import NotchOrbit

final class MonitorSourceTests: XCTestCase {
    func testTheCopyIsReadFromTheMicrophoneOtherAppsRead() {
        XCTAssertEqual(VoiceChanger.monitorSourceUID(outputDeviceUID: AudioDevices.driverFeedUID), AudioDevices.driverMicrophoneUID)
        XCTAssertEqual(VoiceChanger.monitorSourceUID(outputDeviceUID: "BlackHole2ch_UID"), "BlackHole2ch_UID")
        XCTAssertNil(VoiceChanger.monitorSourceUID(outputDeviceUID: nil))
    }
}
