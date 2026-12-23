import XCTest
@testable import NotchOrbit

/// The folder the face server is launched from. A folder without the project in it
/// (it was once saved as ~/Downloads) must be refused with a reason.
final class FaceProjectFolderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("NotchOrbitTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func addServer() throws {
        let server = root.appendingPathComponent("server")
        try FileManager.default.createDirectory(at: server, withIntermediateDirectories: true)
        try Data().write(to: server.appendingPathComponent("__main__.py"))
    }

    private func addPython(executable: Bool) throws {
        let bin = root.appendingPathComponent(".venv/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let python = bin.appendingPathComponent("python")
        try Data("#!/bin/sh\n".utf8).write(to: python)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: python.path)
    }

    func testFolderWithoutTheServerIsRefused() {
        let problem = FaceTransform.projectProblem(at: root)
        XCTAssertEqual(problem?.message, "“\(root.lastPathComponent)” doesn't look like the deep-facial project (no server folder).")
    }

    func testFolderThatDoesNotExistIsRefused() {
        XCTAssertNotNil(FaceTransform.projectProblem(at: root.appendingPathComponent("missing")))
    }

    func testServerWithoutPythonEnvironmentIsRefused() throws {
        try addServer()
        let problem = FaceTransform.projectProblem(at: root)
        XCTAssertEqual(problem?.message, "No Python environment in “\(root.lastPathComponent)”. Run “make setup” and “make models” there first.")
    }

    func testPythonThatIsNotExecutableIsRefused() throws {
        try addServer()
        try addPython(executable: false)
        XCTAssertNotNil(FaceTransform.projectProblem(at: root))
    }

    func testCompleteProjectFolderIsAccepted() throws {
        try addServer()
        try addPython(executable: true)
        XCTAssertNil(FaceTransform.projectProblem(at: root))
    }
}
