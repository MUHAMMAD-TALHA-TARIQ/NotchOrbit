import XCTest
@testable import NotchOrbit

/// An imported model in the settings: the defaults, what is chosen, and what survives
/// saving.
final class CustomBackdropSettingsTests: XCTestCase {
    private let first = CustomBackdrop(id: "11111111-1111-1111-1111-111111111111", name: "Loft")
    private let second = CustomBackdrop(id: "22222222-2222-2222-2222-222222222222", name: "Garden", zoom: 2, turn: 90, height: 0.5)

    func testThereAreNoModelsAndABuiltInSetByDefault() {
        let face = FaceSettings()
        XCTAssertTrue(face.customBackdrops.isEmpty)
        XCTAssertNil(face.backdropCustom)
        XCTAssertEqual(face.backdropChoice, .builtIn(.studio))
        XCTAssertEqual(face.backdropTag, "studio")
    }

    func testAnAddedModelIsChosen() {
        var face = FaceSettings()
        face.addBackdrop(first)
        XCTAssertEqual(face.customBackdrops, [first])
        XCTAssertEqual(face.backdropChoice, .custom(first))
        XCTAssertEqual(face.backdropTag, first.id)
        XCTAssertEqual(face.backdropChoice.title, "Loft")
    }

    func testChoosingByTag() {
        var face = FaceSettings()
        face.addBackdrop(first)
        face.addBackdrop(second)
        face.chooseBackdrop(tag: first.id)
        XCTAssertEqual(face.backdropChoice, .custom(first))
        face.chooseBackdrop(tag: "orbit")
        XCTAssertEqual(face.backdropChoice, .builtIn(.orbit))
        XCTAssertNil(face.backdropCustom, "a built-in set clears the model")
        face.chooseBackdrop(tag: "nothing by this name")
        XCTAssertEqual(face.backdropChoice, .builtIn(.orbit), "a tag that names nothing changes nothing")
    }

    func testRemovingTheChosenModelFallsBackToTheBuiltInSet() {
        var face = FaceSettings()
        face.backdropScene = .skyline
        face.addBackdrop(first)
        face.addBackdrop(second)
        face.removeBackdrop(id: second.id)
        XCTAssertEqual(face.customBackdrops, [first])
        XCTAssertEqual(face.backdropChoice, .builtIn(.skyline))
        XCTAssertNil(face.backdropCustom, "no id of a model that is gone is left behind")
    }

    func testRemovingAnotherModelKeepsTheChoice() {
        var face = FaceSettings()
        face.addBackdrop(first)
        face.addBackdrop(second)
        face.removeBackdrop(id: first.id)
        XCTAssertEqual(face.backdropChoice, .custom(second))
    }

    func testAChoiceThatIsNotInTheListFallsBack() {
        var face = FaceSettings()
        face.backdropScene = .orbit
        face.backdropCustom = second.id
        XCTAssertEqual(face.backdropChoice, .builtIn(.orbit))
    }

    func testModelsAndTheChoiceSurviveSavingAndLoading() throws {
        var settings = AppSettings()
        settings.stats.face.addBackdrop(first)
        settings.stats.face.addBackdrop(second)
        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONEncoder().encode(settings)))
        XCTAssertEqual(loaded.stats.face.customBackdrops, [first, second])
        XCTAssertEqual(loaded.stats.face.backdropChoice, .custom(second))
    }

    /// The models are in an array, where `decodeLenient` fills in nothing.
    func testAModelSavedWithoutItsSlidersLoadsWithTheDefaults() throws {
        var settings = AppSettings()
        settings.stats.face.addBackdrop(second)
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        var stats = try XCTUnwrap(stored["stats"] as? [String: Any])
        var face = try XCTUnwrap(stats["face"] as? [String: Any])
        face["customBackdrops"] = [["id": second.id]]
        stats["face"] = face
        stored["stats"] = stats

        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONSerialization.data(withJSONObject: stored)))
        XCTAssertEqual(loaded.stats.face.customBackdrops, [CustomBackdrop(id: second.id, name: "Model")])
    }

    /// The stored numbers can be edited by hand, and the Settings rows print them: a
    /// turn too large to be a whole number used to stop the app when the page opened.
    func testSlidersOutsideTheirRangesAreHeldToThemWhenLoaded() throws {
        var settings = AppSettings()
        settings.stats.face.addBackdrop(second)
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        var stats = try XCTUnwrap(stored["stats"] as? [String: Any])
        var face = try XCTUnwrap(stats["face"] as? [String: Any])
        face["customBackdrops"] = [["id": second.id, "name": "Garden", "zoom": -5, "turn": 1e19, "height": 40]]
        stats["face"] = face
        stored["stats"] = stats

        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONSerialization.data(withJSONObject: stored)))
        XCTAssertEqual(loaded.stats.face.customBackdrops, [CustomBackdrop(id: second.id, name: "Garden", zoom: 0.5, turn: 180, height: 1)])
    }

    func testSettingsSavedBeforeModelsExistedLoadWithNone() throws {
        var stored = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any])
        var stats = try XCTUnwrap(stored["stats"] as? [String: Any])
        var face = try XCTUnwrap(stats["face"] as? [String: Any])
        XCTAssertNotNil(face.removeValue(forKey: "customBackdrops"))
        stats["face"] = face
        stored["stats"] = stats
        let loaded = try XCTUnwrap(SettingsStore.decodeLenient(JSONSerialization.data(withJSONObject: stored)))
        XCTAssertTrue(loaded.stats.face.customBackdrops.isEmpty)
        XCTAssertEqual(loaded.stats.face.backdropChoice, .builtIn(.studio))
    }
}

/// Where the camera stands for an imported model.
final class BackdropFramingTests: XCTestCase {
    private func framing(_ width: Double, _ height: Double, _ depth: Double,
                         zoom: Double = 1, turn: Double = 0, lift: Double = 0) -> BackdropFraming {
        BackdropFraming(width: width, height: height, depth: depth, zoom: zoom, turn: turn, lift: lift)
    }

    /// Whether a point of the model, after the model is turned, is inside the picture.
    private func isInPicture(_ point: (x: Double, y: Double, z: Double), _ framing: BackdropFraming) -> Bool {
        let x = point.x * cos(framing.turn) + point.z * sin(framing.turn)
        let z = -point.x * sin(framing.turn) + point.z * cos(framing.turn)
        let depth = framing.distance - z
        guard depth > 0 else { return false }
        let slope = tan(BackdropFraming.fieldOfView / 2 * .pi / 180)
        let across = x / (depth * slope * BackdropFraming.aspect)
        let up = (point.y - framing.eyeHeight) / (depth * slope)
        return abs(across) <= 1 && abs(up) <= 1
    }

    func testAtZoomOneTheWholeModelIsInThePictureHoweverItIsTurned() {
        for (width, height, depth) in [(10.0, 2.0, 3.0), (3.0, 10.0, 3.0), (3.0, 2.0, 10.0), (10.0, 10.0, 10.0)] {
            for turn in [0.0, 45.0, 90.0, -135.0, 180.0] {
                let framing = framing(width, height, depth, turn: turn)
                for x in [-width / 2, width / 2] {
                    for y in [0, height] {
                        for z in [-depth / 2, depth / 2] {
                            XCTAssertTrue(isInPicture((x, y, z), framing),
                                          "\(width) x \(height) x \(depth) turned \(turn): corner \(x), \(y), \(z) is cut off")
                        }
                    }
                }
            }
        }
    }

    /// The fit is tight: with a little less room a corner would be cut off.
    func testTheFitWastesLittleRoom() {
        let tall = framing(3, 10, 3)
        let slope = tan(BackdropFraming.fieldOfView / 2 * .pi / 180)
        let radius = (3.0 * 3 + 3 * 3).squareRoot() / 2
        XCTAssertEqual(tall.distance, radius + 5 / slope * BackdropFraming.margin, accuracy: 1e-9)
    }

    func testZoomDividesTheDistance() {
        let near = framing(10, 4, 6, zoom: 2), far = framing(10, 4, 6)
        XCTAssertEqual(near.distance, far.distance / 2, accuracy: 1e-9)
        XCTAssertEqual(near.travel.width, far.travel.width / 2, accuracy: 1e-9, "a zoomed-in model swings no more than a distant one")
    }

    func testHeightMovesTheCamera() {
        XCTAssertEqual(framing(10, 4, 6).eyeHeight, 2, accuracy: 1e-9)
        XCTAssertEqual(framing(10, 4, 6, lift: 1).eyeHeight, 4, accuracy: 1e-9)
        XCTAssertEqual(framing(10, 4, 6, lift: -1).eyeHeight, 0, accuracy: 1e-9)
    }

    func testTurnIsInRadians() {
        XCTAssertEqual(framing(10, 4, 6, turn: 90).turn, .pi / 2, accuracy: 1e-9)
    }

    func testValuesOutsideTheirRangesAreClamped() {
        XCTAssertEqual(framing(10, 4, 6, zoom: 400), framing(10, 4, 6, zoom: 4))
        XCTAssertEqual(framing(10, 4, 6, zoom: 0), framing(10, 4, 6, zoom: 0.5))
        XCTAssertEqual(framing(10, 4, 6, zoom: -3), framing(10, 4, 6, zoom: 0.5))
        XCTAssertEqual(framing(10, 4, 6, turn: 999), framing(10, 4, 6, turn: 180))
        XCTAssertEqual(framing(10, 4, 6, lift: -7), framing(10, 4, 6, lift: -1))
        XCTAssertEqual(framing(10, 4, 6, zoom: .nan, turn: .infinity, lift: .nan), framing(10, 4, 6),
                       "a value that is not a number is the default")
    }
}
