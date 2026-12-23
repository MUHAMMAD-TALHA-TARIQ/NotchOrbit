import Foundation

/// Diagnostics switched on with `NOTCHORBIT_DEBUG=1` in the environment. Read once:
/// `ProcessInfo.environment` copies the whole environment on every access, and some
/// of the call sites run on every mouse move.
enum Debug {
    static let enabled = ProcessInfo.processInfo.environment["NOTCHORBIT_DEBUG"] != nil
    /// `NOTCHORBIT_DEBUG_TAB=stats|weather|mic|camera|clock|timer|notes|clipboard|radar|colors` opens the panel on that tab after launch.
    static let tab = ProcessInfo.processInfo.environment["NOTCHORBIT_DEBUG_TAB"]
    /// `NOTCHORBIT_DEBUG_MAXIMIZE=1` (with `NOTCHORBIT_DEBUG_TAB`) also maximizes that panel;
    /// `=cycle` then restores and maximizes it a few more times, logging how long each
    /// blocks the main thread.
    static let maximize = ProcessInfo.processInfo.environment["NOTCHORBIT_DEBUG_MAXIMIZE"] != nil
    /// `NOTCHORBIT_DEBUG_RIPPLE=1` switches Screen Ripple and all its triggers on for
    /// this run (stored settings are untouched) and logs how much of the screen each
    /// effect changed, so it can be checked without looking at the display.
    static let ripple = enabled && ProcessInfo.processInfo.environment["NOTCHORBIT_DEBUG_RIPPLE"] != nil
}

/// Unbuffered logging to stderr. Silent unless `Debug.enabled`.
func debugLog(_ items: Any...) {
    guard Debug.enabled else { return }
    let line = items.map { "\($0)" }.joined(separator: " ") + "\n"
    FileHandle.standardError.write(Data(line.utf8))
}
