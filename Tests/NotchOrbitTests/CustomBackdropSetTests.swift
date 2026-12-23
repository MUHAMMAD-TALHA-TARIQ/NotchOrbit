import XCTest
import SceneKit
@testable import NotchOrbit

/// A set made from an imported model: how it is placed, lit and framed, and what of the
/// file is left out.
final class CustomBackdropSetTests: XCTestCase {
    private let model = CustomBackdrop(id: UUID().uuidString, name: "Test")

    /// A scene as a file might give it: one box, 4 wide, 2 high and 1 deep, off centre.
    private func boxScene() -> SCNScene {
        let scene = SCNScene()
        let box = SCNNode(geometry: SCNBox(width: 4, height: 2, length: 1, chamferRadius: 0))
        box.position = SCNVector3(30, 7, -12)
        scene.rootNode.addChildNode(box)
        return scene
    }

    /// The node that holds the imported model, in the set's scene.
    private func modelNode(in set: BackdropSet) throws -> SCNNode {
        try XCTUnwrap(set.scene.rootNode.childNodes.first { $0.camera == nil && $0.light == nil })
    }

    private func lights(in set: BackdropSet) -> Int {
        var count = 0
        set.scene.rootNode.enumerateHierarchy { node, _ in if node.light != nil { count += 1 } }
        return count
    }

    func testAModelIsScaledCentredAndStoodOnTheGround() throws {
        let set = try XCTUnwrap(BackdropSet(custom: model, scene: boxScene()))
        let (low, high) = try modelNode(in: set).boundingBox
        XCTAssertEqual(Double(high.x - low.x), BackdropFraming.modelSize, accuracy: 1e-3, "the longest side")
        XCTAssertEqual(Double(high.y - low.y), BackdropFraming.modelSize / 2, accuracy: 1e-3)
        XCTAssertEqual(Double(low.x + high.x), 0, accuracy: 1e-3, "centred left to right")
        XCTAssertEqual(Double(low.z + high.z), 0, accuracy: 1e-3, "centred front to back")
        XCTAssertEqual(Double(low.y), 0, accuracy: 1e-3, "on the ground")
        XCTAssertEqual(set.customID, model.id)
        XCTAssertNotNil(set.camera.camera)
        XCTAssertTrue(set.camera.parent === set.scene.rootNode)
    }

    func testTheCameraStandsWhereTheFramingSays() throws {
        let set = try XCTUnwrap(BackdropSet(custom: model, scene: boxScene()))
        let framing = BackdropFraming(width: 10, height: 5, depth: 2.5, zoom: 1, turn: 0, lift: 0)
        XCTAssertEqual(Double(set.camera.position.z), framing.distance, accuracy: 1e-3)
        XCTAssertEqual(Double(set.camera.position.y), framing.eyeHeight, accuracy: 1e-3)
        set.advance(to: 3, offset: CGPoint(x: 1, y: -1))
        XCTAssertEqual(Double(set.camera.position.x), Double(framing.travel.width), accuracy: 1e-3, "parallax")
        XCTAssertEqual(Double(set.camera.position.y), framing.eyeHeight - Double(framing.travel.height), accuracy: 1e-3)
    }

    func testReframingMovesTheCameraAndKeepsTheScene() throws {
        let set = try XCTUnwrap(BackdropSet(custom: model, scene: boxScene()))
        let scene = set.scene
        let before = Double(set.camera.position.z)
        var closer = model
        closer.zoom = 2
        closer.turn = 90
        closer.height = 1
        set.reframe(closer)
        XCTAssertTrue(set.scene === scene)
        XCTAssertEqual(Double(set.camera.position.z), before / 2, accuracy: 1e-3)
        XCTAssertEqual(Double(set.camera.position.y), 5, accuracy: 1e-3, "at the top of a model 5 high")
        XCTAssertEqual(Double(try modelNode(in: set).eulerAngles.y), .pi / 2, accuracy: 1e-6, "turned a quarter")
    }

    func testALightAndABackgroundAreAddedWhenTheFileHasNone() throws {
        let set = try XCTUnwrap(BackdropSet(custom: model, scene: boxScene()))
        XCTAssertEqual(lights(in: set), 2)
        XCTAssertNotNil(set.scene.background.contents)
        XCTAssertNotNil(set.scene.lightingEnvironment.contents)
    }

    func testTheFilesOwnLightAndBackgroundAreKept() throws {
        let scene = boxScene()
        let lamp = SCNNode()
        lamp.light = SCNLight()
        scene.rootNode.addChildNode(lamp)
        let colour = NSColor(calibratedRed: 0.2, green: 0.6, blue: 0.4, alpha: 1)
        scene.background.contents = colour
        let set = try XCTUnwrap(BackdropSet(custom: model, scene: scene))
        XCTAssertEqual(lights(in: set), 1, "no light is added to a model that has one")
        XCTAssertEqual(set.scene.background.contents as? NSColor, colour)
    }

    func testAnimationsRepeat() throws {
        let scene = boxScene()
        let box = try XCTUnwrap(scene.rootNode.childNodes.first)
        let spin = CABasicAnimation(keyPath: "eulerAngles.y")
        spin.fromValue = 0.0
        spin.toValue = Double.pi
        spin.duration = 2
        box.addAnimation(spin, forKey: "spin")

        _ = try XCTUnwrap(BackdropSet(custom: model, scene: scene))
        let player = try XCTUnwrap(box.animationPlayer(forKey: "spin"))
        XCTAssertEqual(player.animation.repeatCount, .infinity)
        XCTAssertFalse(player.animation.usesSceneTimeBase)
    }

    /// A model's sound is never heard because SceneKit's USD reader does not load sound:
    /// the set strips nothing. (Stripping was tried: SceneKit attaches a node's audio
    /// players a moment after the node is moved, so a removal made while the set is
    /// built is undone.) If a later macOS starts to load sound, this fails, and the set
    /// must then silence the model itself.
    func testSoundInAFileIsNotLoaded() throws {
        let folder = try BackdropModelFiles.folder()
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let sound = try BackdropModelFiles.silence(in: folder)
        let file = folder.appendingPathComponent("loud.usda")
        try BackdropModelFiles.text(spinning: false, sound: sound.lastPathComponent).write(to: file, atomically: true, encoding: .utf8)
        let set = try XCTUnwrap(BackdropSet(custom: model, url: file))
        var names: [String] = []
        set.scene.rootNode.enumerateHierarchy { node, _ in names.append(node.name ?? "") }
        XCTAssertTrue(names.contains("Sound"), "the file's sound is not in the scene at all, so this test proves nothing")

        // SceneKit attaches audio players a moment after it is asked to.
        SCNTransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        var players = 0
        set.scene.rootNode.enumerateHierarchy { node, _ in players += node.audioPlayers.count }
        XCTAssertEqual(players, 0, "the model's sound was loaded")
    }

    func testASceneWithNothingToDrawIsNotASet() {
        XCTAssertNil(BackdropSet(custom: model, scene: SCNScene()))
        let onlyALight = SCNScene()
        let lamp = SCNNode()
        lamp.light = SCNLight()
        onlyALight.rootNode.addChildNode(lamp)
        XCTAssertNil(BackdropSet(custom: model, scene: onlyALight))
    }

    func testMakeFindsAModelByItsIdAndNothingElse() throws {
        let (imported, folder) = try BackdropModelFiles.imported()
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let set = try XCTUnwrap(BackdropSet.make(.custom(imported), folder: folder))
        XCTAssertEqual(set.customID, imported.id)
        XCTAssertNil(BackdropSet.make(.custom(CustomBackdrop(id: UUID().uuidString, name: "Gone")), folder: folder), "no such file")
        XCTAssertNil(BackdropSet.make(.custom(CustomBackdrop(id: "../\(imported.id)", name: "Sneaky")), folder: folder), "not a UUID")
        XCTAssertNil(try XCTUnwrap(BackdropSet.make(.builtIn(.orbit), folder: folder)).customID)
    }

    /// A file's animation arrives as an animation SceneKit plays, not as nothing.
    func testAnImportedFileKeepsItsAnimation() throws {
        let (imported, folder) = try BackdropModelFiles.imported(spinning: true)
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let set = try XCTUnwrap(BackdropSet.make(.custom(imported), folder: folder))
        var players: [SCNAnimationPlayer] = []
        set.scene.rootNode.enumerateHierarchy { node, _ in
            players += node.animationKeys.compactMap { node.animationPlayer(forKey: $0) }
        }
        XCTAssertFalse(players.isEmpty)
        XCTAssertTrue(players.allSatisfy { $0.animation.repeatCount == .infinity })
    }

    func testReframingABuiltInSetDoesNothing() {
        let set = BackdropSet(.studio)
        let before = set.camera.position
        set.reframe(CustomBackdrop(id: UUID().uuidString, name: "Other", zoom: 4))
        XCTAssertEqual(Double(set.camera.position.z), Double(before.z), accuracy: 1e-9)
    }
}
