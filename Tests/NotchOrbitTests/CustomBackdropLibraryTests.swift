import XCTest
import SceneKit
@testable import NotchOrbit

/// Importing a 3D model: what is accepted, what is refused, and that a refusal leaves
/// nothing behind.
final class CustomBackdropLibraryTests: XCTestCase {
    /// NotchOrbit's folder of models, and a folder standing for wherever the person
    /// keeps their files. Both are made for each test and deleted after it.
    private var folders: (library: URL, elsewhere: URL)?
    private var library: URL { folders!.library }
    private var elsewhere: URL { folders!.elsewhere }

    override func setUpWithError() throws {
        let library = try BackdropModelFiles.folder()
        addTeardownBlock { try BackdropModelFiles.discard(library) }
        let elsewhere = try BackdropModelFiles.folder()
        addTeardownBlock { try BackdropModelFiles.discard(elsewhere) }
        folders = (library, elsewhere)
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: library.path).sorted()
    }

    private func refusal(_ result: Result<CustomBackdrop, CustomBackdropLibrary.Refusal>) -> CustomBackdropLibrary.Refusal? {
        if case .failure(let refusal) = result { return refusal }
        return nil
    }

    func testAGoodFileIsCopiedAndDescribed() throws {
        let file = try BackdropModelFiles.usdz(in: elsewhere, named: "Desk Toy")
        let model = try CustomBackdropLibrary.add(file, to: [], in: library).get()
        XCTAssertEqual(model.name, "Desk Toy")
        XCTAssertNotNil(UUID(uuidString: model.id))
        XCTAssertEqual(model.zoom, 1)
        XCTAssertEqual(try files(), ["\(model.id).usdz"])
        XCTAssertEqual(CustomBackdropLibrary.url(for: model.id, in: library)?.lastPathComponent, "\(model.id).usdz")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the original is left where it was")
    }

    func testTheExtensionMayBeInAnyCase() throws {
        let file = try BackdropModelFiles.usdz(in: elsewhere)
        let shouting = elsewhere.appendingPathComponent("Loud.USDZ")
        try FileManager.default.moveItem(at: file, to: shouting)
        XCTAssertNoThrow(try CustomBackdropLibrary.add(shouting, to: [], in: library).get())
    }

    func testAnotherKindOfFileIsRefused() throws {
        let text = elsewhere.appendingPathComponent("notes.txt")
        try "hello".write(to: text, atomically: true, encoding: .utf8)
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(text, to: [], in: library)), .notUSDZ)
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(elsewhere.appendingPathComponent("missing.usdz"), to: [], in: library)), .notUSDZ)
        let directory = elsewhere.appendingPathComponent("folder.usdz", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(directory, to: [], in: library)), .notUSDZ)
        XCTAssertEqual(try files(), [])
    }

    func testAFileThatIsTooBigIsRefusedBeforeItIsCopied() throws {
        let file = try BackdropModelFiles.usdz(in: elsewhere)
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(file, to: [], in: library, maxBytes: 100)), .tooBig)
        XCTAssertEqual(try files(), [])
    }

    func testAFileThatIsNotAnArchiveIsRefused() throws {
        let fake = elsewhere.appendingPathComponent("fake.usdz")
        try "this is not a zip archive".write(to: fake, atomically: true, encoding: .utf8)
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(fake, to: [], in: library)), .notAnArchive)
        XCTAssertEqual(try files(), [], "the copy is deleted")
    }

    func testAnArchiveThatIsNotAModelIsRefused() throws {
        let broken = elsewhere.appendingPathComponent("broken.usdz")
        try Data([0x50, 0x4B, 0x03, 0x04] + [UInt8](repeating: 0, count: 200)).write(to: broken)
        let reason = refusal(CustomBackdropLibrary.add(broken, to: [], in: library))
        XCTAssertTrue(reason == .unreadable || reason == .noShape, "\(String(describing: reason))")
        XCTAssertEqual(try files(), [], "the copy is deleted")
    }

    func testAModelWithTooManyTrianglesIsRefused() throws {
        let file = try BackdropModelFiles.usdz(in: elsewhere)
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(file, to: [], in: library, maxTriangles: 5)), .tooDetailed)
        XCTAssertEqual(try files(), [], "the copy is deleted")
    }

    func testAFullListIsRefused() throws {
        let file = try BackdropModelFiles.usdz(in: elsewhere)
        let full = (0 ..< CustomBackdropLibrary.maxModels).map { CustomBackdrop(id: UUID().uuidString, name: "Model \($0)") }
        XCTAssertEqual(refusal(CustomBackdropLibrary.add(file, to: full, in: library)), .full)
        XCTAssertEqual(try files(), [])
    }

    func testEveryRefusalHasSomethingToSay() {
        let all: [CustomBackdropLibrary.Refusal] = [.full, .notUSDZ, .tooBig, .copyFailed, .notAnArchive, .unreadable, .noShape, .tooDetailed]
        XCTAssertEqual(Set(all.map(\.message)).count, all.count)
        XCTAssertTrue(CustomBackdropLibrary.Refusal.tooBig.message.contains("100 MB"))
        XCTAssertTrue(CustomBackdropLibrary.Refusal.full.message.contains("12"))
    }

    func testRemovingDeletesTheFile() throws {
        let model = try CustomBackdropLibrary.add(try BackdropModelFiles.usdz(in: elsewhere), to: [], in: library).get()
        CustomBackdropLibrary.remove(model, in: library)
        XCTAssertEqual(try files(), [])
        CustomBackdropLibrary.remove(model, in: library) // a second time is harmless
    }

    func testPruningDeletesOnlyModelFilesNothingNames() throws {
        let kept = try CustomBackdropLibrary.add(try BackdropModelFiles.usdz(in: elsewhere, named: "Kept"), to: [], in: library).get()
        let orphan = try CustomBackdropLibrary.add(try BackdropModelFiles.usdz(in: elsewhere, named: "Orphan"), to: [kept], in: library).get()
        try "mine".write(to: library.appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        CustomBackdropLibrary.prune(keeping: [kept], in: library)
        XCTAssertEqual(try files(), ["\(kept.id).usdz", "readme.txt"].sorted())
        XCTAssertNotEqual(kept.id, orphan.id)
        CustomBackdropLibrary.prune(keeping: [], in: library.appendingPathComponent("not there")) // no folder is not an error
    }

    /// The id comes from a file a person can edit and is used to build a path.
    func testOnlyAUUIDBecomesAPath() {
        XCTAssertNil(CustomBackdropLibrary.url(for: "../../Documents/secret", in: library))
        XCTAssertNil(CustomBackdropLibrary.url(for: "", in: library))
        XCTAssertNil(CustomBackdropLibrary.url(for: "studio", in: library))
        let id = "0A0B0C0D-1111-2222-3333-444455556666"
        XCTAssertEqual(CustomBackdropLibrary.url(for: id.lowercased(), in: library)?.path, library.appendingPathComponent("\(id).usdz").path)
    }

    func testNamesAreCleanedCutAndNumbered() {
        let taken = [CustomBackdrop(id: UUID().uuidString, name: "Loft"), CustomBackdrop(id: UUID().uuidString, name: "Loft 2")]
        XCTAssertEqual(CustomBackdropLibrary.name(for: URL(fileURLWithPath: "/tmp/Loft.usdz"), among: []), "Loft")
        XCTAssertEqual(CustomBackdropLibrary.name(for: URL(fileURLWithPath: "/tmp/Loft.usdz"), among: taken), "Loft 3")
        XCTAssertEqual(CustomBackdropLibrary.name(for: URL(fileURLWithPath: "/tmp/  Lo\u{07}ft\n.usdz"), among: []), "Loft")
        XCTAssertEqual(CustomBackdropLibrary.name(for: URL(fileURLWithPath: "/tmp/ \u{07} .usdz"), among: []), "Model", "nothing printable is left")
        let long = String(repeating: "a", count: 90)
        XCTAssertEqual(CustomBackdropLibrary.name(for: URL(fileURLWithPath: "/tmp/\(long).usdz"), among: []).count, CustomBackdropLibrary.maxNameLength)
    }

    func testASceneWithASideThatIsNotANumberIsNotDrawable() {
        for broken in [SCNVector3(CGFloat.nan, 1, 1), SCNVector3(1, CGFloat.nan, 1), SCNVector3(1, 1, CGFloat.nan)] {
            let root = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0))
            root.boundingBox = (min: SCNVector3(0, 0, 0), max: broken)
            XCTAssertFalse(BackdropModelFacts(of: root).drawable, "\(broken)")
        }
    }

    func testWhatASceneHolds() {
        let scene = SCNScene()
        XCTAssertFalse(BackdropModelFacts(of: scene.rootNode).drawable, "an empty scene")
        scene.rootNode.addChildNode(SCNNode(geometry: SCNBox(width: 2, height: 1, length: 4, chamferRadius: 0)))
        let lamp = SCNNode()
        lamp.light = SCNLight()
        scene.rootNode.addChildNode(lamp)
        let facts = BackdropModelFacts(of: scene.rootNode)
        XCTAssertTrue(facts.drawable)
        XCTAssertEqual(facts.shapes, 1)
        XCTAssertEqual(facts.triangles, 12)
        XCTAssertTrue(facts.hasLight)
        XCTAssertEqual(facts.largestSide, 4, accuracy: 1e-6)
    }
}
