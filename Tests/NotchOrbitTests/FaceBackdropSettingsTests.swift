import XCTest
@testable import NotchOrbit

/// The two settings of the 3D background, and settings saved before it existed.
final class FaceBackdropSettingsTests: XCTestCase {
    func testTheBackgroundIsOffByDefault() {
        XCTAssertFalse(FaceSettings().backdrop)
        XCTAssertEqual(FaceSettings().backdropScene, .studio)
    }

    func testSettingsSavedBeforeTheBackgroundExistedLoadWithItOff() throws {
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any])
        var stats = try XCTUnwrap(stored["stats"] as? [String: Any])
        var face = try XCTUnwrap(stats["face"] as? [String: Any])
        XCTAssertNotNil(face.removeValue(forKey: "backdrop"))
        XCTAssertNotNil(face.removeValue(forKey: "backdropScene"))
        face["enabled"] = true
        stats["face"] = face
        stored["stats"] = stats

        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONSerialization.data(withJSONObject: stored)))
        XCTAssertTrue(loaded.stats.face.enabled, "what was saved is kept")
        XCTAssertFalse(loaded.stats.face.backdrop)
        XCTAssertEqual(loaded.stats.face.backdropScene, .studio)
    }

    func testTheChoiceSurvivesSavingAndLoading() throws {
        var settings = AppSettings()
        settings.stats.face.backdrop = true
        settings.stats.face.backdropScene = .orbit
        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONEncoder().encode(settings)))
        XCTAssertTrue(loaded.stats.face.backdrop)
        XCTAssertEqual(loaded.stats.face.backdropScene, .orbit)
    }

    func testSettingsThatAreNotSettingsAreRefused() {
        XCTAssertNil(SettingsStore.decodeLenient(Data("not json".utf8)))
    }
}
