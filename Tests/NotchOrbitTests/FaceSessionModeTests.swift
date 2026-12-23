import XCTest
import AppKit
@testable import NotchOrbit

/// A session swaps the face, or only replaces the room: which, and what changes it.
final class FaceSessionModeTests: XCTestCase {
    private func settings(swap: Bool, backdrop: Bool) -> FaceSettings {
        var face = FaceSettings()
        face.swap = swap
        face.backdrop = backdrop
        return face
    }

    // MARK: The setting

    func testTheSwapIsOnByDefault() {
        XCTAssertTrue(FaceSettings().swap)
    }

    func testSettingsSavedBeforeTheSwitchExistedLoadWithTheSwapOn() throws {
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any])
        var stats = try XCTUnwrap(stored["stats"] as? [String: Any])
        var face = try XCTUnwrap(stats["face"] as? [String: Any])
        XCTAssertNotNil(face.removeValue(forKey: "swap"))
        stats["face"] = face
        stored["stats"] = stats
        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONSerialization.data(withJSONObject: stored)))
        XCTAssertTrue(loaded.stats.face.swap)
    }

    func testSwitchingItOffSurvivesSavingAndLoading() throws {
        var saved = AppSettings()
        saved.stats.face.swap = false
        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONEncoder().encode(saved)))
        XCTAssertFalse(loaded.stats.face.swap)
    }

    // MARK: The mode

    func testEachCombinationOfSwitchesHasItsMode() {
        XCTAssertEqual(FaceTransform.mode(for: settings(swap: true, backdrop: false)), .face)
        XCTAssertEqual(FaceTransform.mode(for: settings(swap: true, backdrop: true)), .face)
        XCTAssertEqual(FaceTransform.mode(for: settings(swap: false, backdrop: true)), .background)
        XCTAssertNil(FaceTransform.mode(for: settings(swap: false, backdrop: false)))
    }

    func testWhatAChangeMeansForAFaceSession() {
        XCTAssertEqual(FaceTransform.modeChange(in: .face, to: settings(swap: true, backdrop: false)), .none)
        XCTAssertEqual(FaceTransform.modeChange(in: .face, to: settings(swap: true, backdrop: true)), .none)
        XCTAssertEqual(FaceTransform.modeChange(in: .face, to: settings(swap: false, backdrop: true)), .dropSwap)
        XCTAssertEqual(FaceTransform.modeChange(in: .face, to: settings(swap: false, backdrop: false)), .stop)
    }

    func testWhatAChangeMeansForABackgroundSession() {
        XCTAssertEqual(FaceTransform.modeChange(in: .background, to: settings(swap: false, backdrop: true)), .none)
        XCTAssertEqual(FaceTransform.modeChange(in: .background, to: settings(swap: true, backdrop: true)), .askConsent,
                       "a swap never starts inside a session")
        XCTAssertEqual(FaceTransform.modeChange(in: .background, to: settings(swap: true, backdrop: false)), .askConsent)
        XCTAssertEqual(FaceTransform.modeChange(in: .background, to: settings(swap: false, backdrop: false)), .stop)
    }

    // MARK: The handshake

    func testABackgroundStartCarriesNoConsentAndNoIdentity() {
        let message = FaceTransform.startMessage(mode: .background, identity: "abc123", consent: true, face: FaceSettings())
        XCTAssertEqual(message["type"] as? String, "start")
        XCTAssertEqual(message["mode"] as? String, "background")
        XCTAssertNil(message["performer_consent"], "even when the caller passes one")
        XCTAssertNil(message["identity_id"])
        XCTAssertNotNil(message["vcam"])
        XCTAssertNotNil(message["options"])
    }

    func testAFaceStartNamesTheIdentityAndCarriesTheConsentItWasGiven() {
        let message = FaceTransform.startMessage(mode: .face, identity: "abc123", consent: true, face: FaceSettings())
        XCTAssertEqual(message["mode"] as? String, "face")
        XCTAssertEqual(message["identity_id"] as? String, "abc123")
        XCTAssertEqual(message["performer_consent"] as? Bool, true)
        let refused = FaceTransform.startMessage(mode: .face, identity: "abc123", consent: false, face: FaceSettings())
        XCTAssertEqual(refused["performer_consent"] as? Bool, false, "consent is never made up")
    }

    func testAServerTooOldForABackgroundSessionIsNamed() {
        let old = "performer consent is required to start a live session"
        XCTAssertEqual(FaceTransform.closeReason(serverError: old, wasLive: false, mode: .background), FaceTransform.backgroundUnsupported)
        XCTAssertEqual(FaceTransform.closeReason(serverError: old, wasLive: false, mode: .face), "Face server: \(old)")
        XCTAssertEqual(FaceTransform.closeReason(serverError: "identity not found", wasLive: false, mode: .background),
                       "Face server: identity not found")
        XCTAssertEqual(FaceTransform.closeReason(serverError: nil, wasLive: true, mode: .background), "The face server closed the connection.")
        XCTAssertEqual(FaceTransform.closeReason(serverError: nil, wasLive: false, mode: nil), "Couldn't connect to the face server.")
    }

    // MARK: The controls

    func testTheStartButtonFollowsTheSwitches() {
        XCTAssertEqual(FaceControlBar.startButton(for: .face).title, "Transform")
        XCTAssertEqual(FaceControlBar.startButton(for: .background).title, "Start Background")
        XCTAssertTrue(FaceControlBar.startButton(for: nil).tip.contains("Switch on"))
        for mode in [FaceTransform.SessionMode.face, .background] {
            XCTAssertNotNil(NSImage(systemSymbolName: FaceControlBar.startButton(for: mode).symbol, accessibilityDescription: nil))
        }
    }

    func testTheStatusSaysWhatTheSessionIsDoing() {
        XCTAssertEqual(FaceControlBar.liveStatus(mode: .background, transformed: false), "background only")
        XCTAssertEqual(FaceControlBar.liveStatus(mode: .face, transformed: true), "transforming")
        XCTAssertEqual(FaceControlBar.liveStatus(mode: .face, transformed: false), "no face")
    }

    func testSwitchingTheSwapSaysWhatASessionWillDo() {
        XCTAssertTrue(FaceControlBar.swapToast(on: true, backdrop: false).contains("AI TRANSFORMED"))
        XCTAssertTrue(FaceControlBar.swapToast(on: false, backdrop: true).contains("your own face"))
        XCTAssertTrue(FaceControlBar.swapToast(on: false, backdrop: false).contains("Switch on 3D Background"))
    }

    func testTheMenuOffersTheFaceSwap() throws {
        let bar = FaceControlBar(frame: CGRect(x: 0, y: 0, width: 600, height: 30))
        var face = settings(swap: false, backdrop: true)
        bar.settings = face
        XCTAssertEqual(try XCTUnwrap(bar.makeMoreMenu().items.first { $0.title == "Face Swap" }).state, .off)
        face.swap = true
        bar.settings = face
        let item = try XCTUnwrap(bar.makeMoreMenu().items.first { $0.title == "Face Swap" })
        XCTAssertEqual(item.state, .on)
        XCTAssertTrue(item.isEnabled)
    }
}
