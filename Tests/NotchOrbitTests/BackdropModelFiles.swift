import Foundation
import SceneKit
@testable import NotchOrbit

/// Test models, written by the tests, so the repository holds no binary file.
enum BackdropModelFiles {
    private static let prefix = "NotchOrbitTests-"

    /// A new, empty folder in the temporary directory.
    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Deletes a folder that `folder()` made, and refuses anything else: a test's
    /// clean-up must never be able to delete a path it did not create.
    static func discard(_ url: URL) throws {
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        guard url.lastPathComponent.hasPrefix(prefix), UUID(uuidString: String(url.lastPathComponent.dropFirst(prefix.count))) != nil,
              parent == FileManager.default.temporaryDirectory.standardizedFileURL.path else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try FileManager.default.removeItem(at: url)
    }

    /// USD text for one flat box, 1.6 wide. `spinning` turns it half a turn in two
    /// seconds. `sound` names an audio file beside the model for it to play.
    static func text(spinning: Bool, sound: String? = nil) -> String {
        let turn = spinning
            ? "float xformOp:rotateY.timeSamples = { 0: 0, 24: 90, 48: 180 }"
            : "float xformOp:rotateY = 0"
        let audio = sound.map { """

                def SpatialAudio "Sound"
                {
                    uniform token auralMode = "nonSpatial"
                    uniform asset filePath = @\($0)@
                    uniform token playbackMode = "loopFromStart"
                }
            """ } ?? ""
        return """
        #usda 1.0
        (
            defaultPrim = "World"
            endTimeCode = 48
            startTimeCode = 0
            timeCodesPerSecond = 24
            upAxis = "Y"
            metersPerUnit = 1
        )

        def Xform "World"
        {
            def Xform "Spinner"
            {
                \(turn)
                uniform token[] xformOpOrder = ["xformOp:rotateY"]

                def Mesh "Box"
                {
                    uniform token subdivisionScheme = "none"
                    int[] faceVertexCounts = [4, 4, 4, 4, 4, 4]
                    int[] faceVertexIndices = [0, 1, 3, 2, 4, 6, 7, 5, 0, 4, 5, 1, 2, 3, 7, 6, 0, 2, 6, 4, 1, 5, 7, 3]
                    point3f[] points = [(-0.8, -0.3, -0.2), (0.8, -0.3, -0.2), (-0.8, 0.3, -0.2), (0.8, 0.3, -0.2), (-0.8, -0.3, 0.2), (0.8, -0.3, 0.2), (-0.8, 0.3, 0.2), (0.8, 0.3, 0.2)]
                    color3f[] primvars:displayColor = [(0.9, 0.3, 0.2)]
                }
        \(audio)
            }
        }

        """
    }

    /// Writes the model as `<name>.usdz` in `folder`, through SceneKit's own exporter.
    static func usdz(in folder: URL, named name: String = "Desk Toy", spinning: Bool = false) throws -> URL {
        let source = folder.appendingPathComponent("\(name)-source.usda")
        try text(spinning: spinning).write(to: source, atomically: true, encoding: .utf8)
        let scene = try SCNScene(url: source, options: nil)
        let file = folder.appendingPathComponent("\(name).usdz")
        guard scene.write(to: file, options: nil, delegate: nil, progressHandler: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.removeItem(at: source)
        return file
    }

    /// A model imported the way the app imports one, and the folder it lives in. The
    /// caller removes that folder.
    static func imported(spinning: Bool = false) throws -> (model: CustomBackdrop, folder: URL) {
        let library = try folder()
        let elsewhere = try folder()
        let model = try CustomBackdropLibrary.add(try usdz(in: elsewhere, spinning: spinning), to: [], in: library).get()
        try discard(elsewhere)
        return (model, library)
    }

    /// A tenth of a second of silence as a WAV file, for a test that needs a sound.
    static func silence(in folder: URL) throws -> URL {
        let samples = 4410, bytes = samples * 2
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(44100)); append(UInt32(88200)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(bytes))
        data.append(Data(count: bytes))
        let file = folder.appendingPathComponent("silence.wav")
        try data.write(to: file)
        return file
    }
}
