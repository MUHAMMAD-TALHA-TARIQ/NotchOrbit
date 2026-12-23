import Foundation
import SceneKit

/// What an imported scene holds, for deciding whether it can be a set.
struct BackdropModelFacts {
    /// Nodes with something to draw.
    let shapes: Int
    /// An estimate of the triangles drawn. SceneKit reports polygons for a USD mesh and
    /// may subdivide them, so a polygon counts as two triangles and each subdivision
    /// level multiplies by four.
    let triangles: Int
    let hasLight: Bool
    /// The longest side of the box around everything, in the file's own units.
    let largestSide: Double

    init(of root: SCNNode) {
        var shapes = 0, triangles = 0, hasLight = false
        root.enumerateHierarchy { node, _ in
            if node.light != nil { hasLight = true }
            guard let geometry = node.geometry else { return }
            shapes += 1
            let refined = 1 << (2 * min(max(geometry.subdivisionLevel, 0), 4))
            for element in geometry.elements {
                triangles += element.primitiveCount * (element.primitiveType == .polygon ? 2 : 1) * refined
            }
        }
        let (low, high) = root.boundingBox
        self.shapes = shapes
        self.triangles = triangles
        self.hasLight = hasLight
        // `max` passes over a side that is not a number, so each is checked by itself.
        let sides = [high.x - low.x, high.y - low.y, high.z - low.z].map { Double($0) }
        largestSide = sides.allSatisfy(\.isFinite) ? (sides.max() ?? 0) : .nan
    }

    /// Whether there is something to draw and a size to fit it by.
    var drawable: Bool { shapes > 0 && largestSide.isFinite && largestSide > 0 }
}

/// Imported 3D models on disk: what may be imported, where it is kept, and removing it.
/// The list of models itself is `FaceSettings.customBackdrops`.
///
/// A model file is parsed by the system's USD reader inside this process, so `add` is
/// the only way one gets in, and it accepts a file only from what it can check: the
/// extension, the kind of file, the size, the archive signature, and then what the
/// parsed scene holds.
enum CustomBackdropLibrary {
    static let maxModels = 12
    static let maxBytes = 100 * 1024 * 1024
    static let maxTriangles = 2_000_000
    static let maxNameLength = 40
    /// The first bytes of a zip archive, which is what a `.usdz` is.
    private static let signature: [UInt8] = [0x50, 0x4B, 0x03, 0x04]

    /// Why a file was not imported.
    enum Refusal: Error, Equatable {
        case full, notUSDZ, tooBig, copyFailed, notAnArchive, unreadable, noShape, tooDetailed

        /// For the alert.
        var message: String {
            switch self {
            case .full:         return "NotchOrbit keeps up to \(CustomBackdropLibrary.maxModels) models. Remove one first."
            case .notUSDZ:      return "Choose a .usdz file."
            case .tooBig:       return "That file is larger than \(CustomBackdropLibrary.maxBytes / 1024 / 1024) MB."
            case .copyFailed:   return "The file could not be copied into NotchOrbit's folder."
            case .notAnArchive: return "That file is not a USDZ archive."
            case .unreadable:   return "The model could not be read."
            case .noShape:      return "The model has nothing to draw."
            case .tooDetailed:  return "The model has more than \(CustomBackdropLibrary.maxTriangles.formatted()) triangles."
            }
        }
    }

    /// `~/Library/Application Support/NotchOrbit/Backdrops`
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("NotchOrbit/Backdrops", isDirectory: true)
    }

    /// The file of the model with this id. Nil unless the id is a UUID: the id comes
    /// from the settings blob, which a person can edit, and it is used to build a path.
    /// The path is built from the parsed UUID, never from the text that was stored.
    static func url(for id: String, in folder: URL = folder) -> URL? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        return folder.appendingPathComponent(uuid.uuidString + ".usdz")
    }

    /// Checks `source`, copies it into `folder` and describes it. The caller adds the
    /// result to the settings. Blocking (it parses the file), so call it off the main
    /// thread. A refused file leaves nothing in `folder`.
    static func add(_ source: URL, to existing: [CustomBackdrop], in folder: URL = folder,
                    maxBytes: Int = maxBytes, maxTriangles: Int = maxTriangles) -> Result<CustomBackdrop, Refusal> {
        do {
            return .success(try copyAndCheck(source, existing: existing, folder: folder, maxBytes: maxBytes, maxTriangles: maxTriangles))
        } catch let refusal as Refusal {
            NSLog("NotchOrbit: 3D model not imported: \(refusal)")
            return .failure(refusal)
        } catch {
            // The folder could not be made or the file not copied. The error's own
            // description names the file, so only its code is logged.
            let reason = error as NSError
            NSLog("NotchOrbit: 3D model not imported: copy failed (\(reason.domain) \(reason.code))")
            return .failure(.copyFailed)
        }
    }

    private static func copyAndCheck(_ source: URL, existing: [CustomBackdrop], folder: URL,
                                     maxBytes: Int, maxTriangles: Int) throws -> CustomBackdrop {
        guard existing.count < maxModels else { throw Refusal.full }
        let file = source.resolvingSymlinksInPath()
        guard file.pathExtension.lowercased() == "usdz", let bytes = regularFileSize(file) else { throw Refusal.notUSDZ }
        guard bytes <= maxBytes else { throw Refusal.tooBig }
        let id = UUID().uuidString
        guard let copy = url(for: id, in: folder) else { throw Refusal.copyFailed }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            // Inside the clean-up: a copy that fails part-way may leave part of a file.
            try FileManager.default.copyItem(at: file, to: copy)
            try inspect(copy, maxBytes: maxBytes, maxTriangles: maxTriangles)
        } catch {
            delete(copy)
            throw error
        }
        return CustomBackdrop(id: id, name: name(for: source, among: existing))
    }

    /// The checks made on NotchOrbit's own copy, so that what was checked is what will
    /// be drawn.
    private static func inspect(_ copy: URL, maxBytes: Int, maxTriangles: Int) throws {
        guard let bytes = regularFileSize(copy), bytes <= maxBytes else { throw Refusal.tooBig }
        guard hasSignature(copy) else { throw Refusal.notAnArchive }
        // Why the reader refused it is of no use to the person; `unreadable` is what
        // they are told and what is logged.
        guard let scene = try? SCNScene(url: copy, options: nil) else { throw Refusal.unreadable }
        let facts = BackdropModelFacts(of: scene.rootNode)
        guard facts.drawable else { throw Refusal.noShape }
        guard facts.triangles <= maxTriangles else { throw Refusal.tooDetailed }
    }

    /// The size of a regular file. Nil for a folder, a device, or a file that is not there.
    private static func regularFileSize(_ url: URL) -> Int? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true else { return nil }
        return values.fileSize
    }

    private static func hasSignature(_ url: URL) -> Bool {
        // Mapped, so a large file is not read in to look at four bytes.
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        return data.prefix(signature.count).elementsEqual(signature)
    }

    /// The file's name without its extension, made fit to show in a menu, and numbered
    /// when the list already has that name.
    static func name(for source: URL, among existing: [CustomBackdrop]) -> String {
        let raw = source.deletingPathExtension().lastPathComponent
        let printable = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        let trimmed = printable.trimmingCharacters(in: .whitespaces)
        let base = trimmed.isEmpty ? "Model" : String(trimmed.prefix(maxNameLength))
        var name = base
        var number = 2
        // At most `maxModels` rounds: each one skips a name some model already has.
        while existing.contains(where: { $0.name == name }) {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }

    /// Deletes the model's file. The caller takes the model out of the settings.
    static func remove(_ model: CustomBackdrop, in folder: URL = folder) {
        guard let file = url(for: model.id, in: folder) else { return }
        delete(file)
    }

    /// Deletes every `.usdz` in `folder` that no model in `models` names: what a crash
    /// between copying a file and saving the settings leaves behind, and any file a
    /// delete failed on earlier.
    static func prune(keeping models: [CustomBackdrop], in folder: URL = folder) {
        let kept = Set(models.compactMap { url(for: $0.id, in: folder)?.lastPathComponent })
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return // No folder yet: nothing was ever imported.
        } catch {
            let reason = error as NSError
            NSLog("NotchOrbit: 3D model folder not read: \(reason.domain) \(reason.code)")
            return
        }
        for file in files where file.pathExtension.lowercased() == "usdz" && !kept.contains(file.lastPathComponent) {
            delete(file)
        }
    }

    /// A file that cannot be deleted is logged and tried again by the next `prune`.
    private static func delete(_ file: URL) {
        do {
            try FileManager.default.removeItem(at: file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Already gone, which is what was wanted.
        } catch {
            let reason = error as NSError
            NSLog("NotchOrbit: 3D model file not deleted: \(reason.domain) \(reason.code)")
        }
    }
}
