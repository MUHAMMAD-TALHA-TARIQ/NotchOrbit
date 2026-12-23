import XCTest
import SceneKit
@testable import NotchOrbit

/// The built-in sets: each one builds, has a camera, and moves only with the time it is given.
final class BackdropSceneTests: XCTestCase {
    /// The raw values are what is stored in the settings; renaming one would lose the choice.
    func testStoredNamesAndTitles() {
        XCTAssertEqual(BackdropScene.allCases.map(\.rawValue), ["studio", "skyline", "orbit"])
        XCTAssertEqual(BackdropScene.allCases.map(\.title), ["Studio", "Skyline", "Orbit"])
    }

    func testEverySetBuildsWithACameraAndSomethingToLookAt() {
        for scene in BackdropScene.allCases {
            let set = BackdropSet(scene)
            XCTAssertNotNil(set.camera.camera, "\(scene) has no camera")
            XCTAssertTrue(set.camera.parent === set.scene.rootNode, "\(scene): the camera is not in the scene")
            XCTAssertGreaterThan(set.scene.rootNode.childNodes.count, 3, "\(scene) is empty")
        }
    }

    func testASetIsTheSameEveryTimeItIsBuilt() {
        for scene in BackdropScene.allCases {
            let first = BackdropSet(scene), second = BackdropSet(scene)
            XCTAssertEqual(first.scene.rootNode.childNodes.count, second.scene.rootNode.childNodes.count, "\(scene)")
            let a = first.scene.rootNode.childNodes.map(\.position), b = second.scene.rootNode.childNodes.map(\.position)
            for (p, q) in zip(a, b) {
                XCTAssertEqual(p.x, q.x, accuracy: 1e-9, "\(scene)")
                XCTAssertEqual(p.y, q.y, accuracy: 1e-9, "\(scene)")
                XCTAssertEqual(p.z, q.z, accuracy: 1e-9, "\(scene)")
            }
        }
    }

    func testTheCameraFollowsTheOffsetAndComesBack() {
        for scene in BackdropScene.allCases {
            let set = BackdropSet(scene)
            let home = set.camera.position
            set.advance(to: 0, offset: CGPoint(x: 1, y: 1))
            XCTAssertGreaterThan(set.camera.position.x, home.x, "\(scene)")
            XCTAssertGreaterThan(set.camera.position.y, home.y, "\(scene)")
            XCTAssertEqual(set.camera.position.z, home.z, accuracy: 1e-9, "\(scene): the camera only slides sideways and up")
            set.advance(to: 0, offset: CGPoint(x: -1, y: -1))
            XCTAssertLessThan(set.camera.position.x, home.x, "\(scene)")
            XCTAssertLessThan(set.camera.position.y, home.y, "\(scene)")
            set.advance(to: 0, offset: .zero)
            XCTAssertEqual(set.camera.position.x, home.x, accuracy: 1e-9, "\(scene)")
            XCTAssertEqual(set.camera.position.y, home.y, accuracy: 1e-9, "\(scene)")
        }
    }

    /// Motion comes from the time passed in, so the same time gives the same picture.
    func testTheSameTimeGivesTheSameSet() {
        let set = BackdropSet(.orbit)
        set.advance(to: 12, offset: .zero)
        let turned = set.scene.rootNode.childNodes.map(\.eulerAngles.y)
        set.advance(to: 40, offset: .zero)
        XCTAssertNotEqual(set.scene.rootNode.childNodes.map(\.eulerAngles.y), turned, "nothing in the orbit set moved in 28 s")
        set.advance(to: 12, offset: .zero)
        XCTAssertEqual(set.scene.rootNode.childNodes.map(\.eulerAngles.y), turned)
    }

    func testSeededNumbersRepeat() {
        var a = SeededGenerator(seed: 7), b = SeededGenerator(seed: 7), c = SeededGenerator(seed: 8)
        let first = (0 ..< 5).map { _ in a.next() }
        XCTAssertEqual(first, (0 ..< 5).map { _ in b.next() })
        XCTAssertNotEqual(first, (0 ..< 5).map { _ in c.next() })
    }

    func testThePicturesTheSetsUseAreDrawn() {
        XCTAssertEqual(BackdropPaint.sky()?.height, 256)
        XCTAssertEqual(BackdropPaint.windows(seed: 7)?.width, 64)
        XCTAssertEqual(BackdropPaint.stars(seed: 23)?.width, 1024)
        XCTAssertEqual(BackdropPaint.bands(seed: 5)?.height, 256)
    }
}
