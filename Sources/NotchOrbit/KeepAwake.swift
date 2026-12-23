import Foundation
import IOKit.pwr_mgt

/// The Keep Awake button: while on, the display (and so the Mac) does not go to sleep
/// from being idle. The system drops the assertion by itself if the app quits or crashes.
final class KeepAwake {
    static let shared = KeepAwake()

    private var assertion = IOPMAssertionID(0)
    private(set) var isOn = false

    /// True when the state is now `on`.
    @discardableResult
    func set(_ on: Bool) -> Bool {
        guard on != isOn else { return true }
        if on {
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                     IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "NotchOrbit Keep Awake" as CFString, &assertion)
            guard result == kIOReturnSuccess else { return false }
            isOn = true
        } else {
            IOPMAssertionRelease(assertion)
            assertion = IOPMAssertionID(0)
            isOn = false
        }
        return true
    }
}
