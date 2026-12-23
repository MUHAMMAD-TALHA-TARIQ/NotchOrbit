import XCTest
@testable import NotchOrbit

/// How a live face session reads a change of settings: whether it starts, stops or
/// changes the 3D background.
final class FaceBackdropWiringTests: XCTestCase {
    private func settings(on: Bool, _ scene: BackdropScene = .studio) -> FaceSettings {
        var face = FaceSettings()
        face.backdrop = on
        face.backdropScene = scene
        return face
    }

    func testSwitchingItOnStartsTheChosenSet() {
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: false), to: settings(on: true, .skyline)), .start(.builtIn(.skyline)))
    }

    func testSwitchingItOffStopsIt() {
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true, .orbit), to: settings(on: false, .orbit)), .stop)
    }

    func testChoosingAnotherSetWhileItIsOnShowsThatSet() {
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true, .studio), to: settings(on: true, .orbit)), .show(.builtIn(.orbit)))
    }

    func testNothingHappensWhenNothingAboutItChanged() {
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true, .studio), to: settings(on: true, .studio)), .none)
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: false, .studio), to: settings(on: false, .orbit)), .none,
                       "choosing a set while it is off draws nothing")
        var other = settings(on: true)
        other.stayOn = true
        other.preserveMouth = true
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true), to: other), .none, "other options are not its business")
    }

    func testTheMessagesSayWhatToDo() {
        XCTAssertTrue(FaceTransform.backdropStartFailure.contains("Turn it off"))
        XCTAssertNotEqual(FaceTransform.backdropStartFailure, FaceTransform.backdropStopped)
    }

    private let loft = CustomBackdrop(id: "11111111-1111-1111-1111-111111111111", name: "Loft")

    private func settings(on: Bool, showing model: CustomBackdrop) -> FaceSettings {
        var face = settings(on: on)
        face.addBackdrop(model)
        return face
    }

    func testSwitchingItOnWithAModelChosenStartsThatModel() {
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: false, showing: loft), to: settings(on: true, showing: loft)),
                       .start(.custom(loft)))
    }

    func testChoosingAModelWhileItIsOnShowsIt() {
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true), to: settings(on: true, showing: loft)), .show(.custom(loft)))
    }

    func testMovingASliderShowsTheModelAgain() {
        var turned = loft
        turned.turn = 45
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true, showing: loft), to: settings(on: true, showing: turned)),
                       .show(.custom(turned)))
    }

    func testRemovingTheModelOnShowShowsTheBuiltInSet() {
        var removed = settings(on: true, showing: loft)
        removed.removeBackdrop(id: loft.id)
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true, showing: loft), to: removed), .show(.builtIn(.studio)))
    }

    func testAModelThatIsNotOnShowChangesNothing() {
        var more = settings(on: true)
        more.customBackdrops.append(loft)
        XCTAssertEqual(FaceTransform.backdropChange(from: settings(on: true), to: more), .none)
    }

    func testTheNoticeForAFailedSwitchNamesTheModel() {
        XCTAssertTrue(FaceTransform.backdropNotShown("Loft").contains("“Loft”"))
        XCTAssertTrue(FaceTransform.backdropNotShown("Loft").contains("left as it was"))
    }
}
