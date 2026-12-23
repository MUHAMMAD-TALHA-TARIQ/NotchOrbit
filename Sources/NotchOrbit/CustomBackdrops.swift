import Foundation

/// One imported 3D model and how it is framed behind the person.
struct CustomBackdrop: Codable, Equatable, Identifiable {
    /// A UUID. The model's file is `<id>.usdz` in `CustomBackdropLibrary.folder`.
    var id: String
    /// Shown in the pickers; taken from the imported file's name.
    var name: String
    /// How close the camera stands: 1 fits the whole model in the picture.
    var zoom: Double
    /// The model turned about its vertical axis, in degrees.
    var turn: Double
    /// The camera raised (or lowered) by this share of half the model's height.
    var height: Double

    init(id: String, name: String, zoom: Double = 1, turn: Double = 0, height: Double = 0) {
        self.id = id
        self.name = name
        self.zoom = zoom
        self.turn = turn
        self.height = height
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, zoom, turn, height
    }

    /// Every field but the id has a default. `SettingsStore.decodeLenient` fills in
    /// defaults for dictionaries only, and the models are stored in an array, so a
    /// model saved without one of these fields would otherwise make the whole settings
    /// blob unreadable.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? "Model"
        // Held to the sliders' ranges here, where the stored values arrive: the blob can
        // be edited by hand, and the rows in Settings show these numbers as they are.
        zoom = BackdropFraming.clamp(try values.decodeIfPresent(Double.self, forKey: .zoom) ?? 1, to: BackdropFraming.zoomRange, or: 1)
        turn = BackdropFraming.clamp(try values.decodeIfPresent(Double.self, forKey: .turn) ?? 0, to: BackdropFraming.turnRange, or: 0)
        height = BackdropFraming.clamp(try values.decodeIfPresent(Double.self, forKey: .height) ?? 0, to: BackdropFraming.heightRange, or: 0)
    }
}

/// The set a session draws: a built-in one or an imported model.
enum BackdropChoice: Equatable {
    case builtIn(BackdropScene)
    case custom(CustomBackdrop)

    var title: String {
        switch self {
        case .builtIn(let scene): return scene.title
        case .custom(let model):  return model.name
        }
    }
}

/// Where the camera stands for an imported model, from the model's size once it is
/// scaled (see `modelSize`) and the three sliders. Pure, so the rules are tested
/// without drawing anything.
///
/// The model stands on the ground with its middle over the origin. The camera is on the
/// z axis, level, looking at the model's vertical axis.
struct BackdropFraming: Equatable {
    static let zoomRange: ClosedRange<Double> = 0.5...4
    static let turnRange: ClosedRange<Double> = -180...180
    static let heightRange: ClosedRange<Double> = -1...1
    /// The longest side of an imported model once it is scaled, in scene units.
    static let modelSize: Double = 10
    /// The camera's vertical field of view, in degrees.
    static let fieldOfView: Double = 48
    /// The shape of the picture the fit is made for.
    static let aspect: Double = 16.0 / 9.0
    /// Room left around the model at Zoom 1.
    static let margin: Double = 1.08

    /// How far in front of the model's vertical axis the camera stands.
    let distance: Double
    /// The height of the camera and of the point it looks at.
    let eyeHeight: Double
    /// The model's turn, in radians.
    let turn: Double
    /// How far the camera travels for parallax when the person is at the edge of the frame.
    let travel: CGSize

    /// `zoom`, `turn` and `lift` are clamped to their ranges here, because they come
    /// from the settings blob, which a person can edit.
    init(width: Double, height: Double, depth: Double, zoom: Double, turn: Double, lift: Double) {
        let zoom = Self.clamp(zoom, to: Self.zoomRange, or: 1)
        let turn = Self.clamp(turn, to: Self.turnRange, or: 0)
        let lift = Self.clamp(lift, to: Self.heightRange, or: 0)
        let slope = tan(Self.fieldOfView / 2 * .pi / 180)
        // The model may be turned, so the fit is made for the cylinder around it.
        let radius = (width * width + depth * depth).squareRoot() / 2
        let fit = max(height / 2 / slope, radius / (slope * Self.aspect))
        distance = (radius + fit * Self.margin) / zoom
        eyeHeight = height / 2 * (1 + lift)
        self.turn = turn * .pi / 180
        travel = CGSize(width: distance * 0.1, height: distance * 0.045)
    }

    /// `value` inside `range`; `fallback` when it is not a number.
    static func clamp(_ value: Double, to range: ClosedRange<Double>, or fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

extension FaceSettings {
    /// The set a session draws. A chosen model that is no longer in the list falls back
    /// to the built-in set.
    var backdropChoice: BackdropChoice {
        if let id = backdropCustom, let model = customBackdrops.first(where: { $0.id == id }) {
            return .custom(model)
        }
        return .builtIn(backdropScene)
    }

    /// What a picker stores for the current choice: a built-in set's raw value or a
    /// model's id.
    var backdropTag: String {
        switch backdropChoice {
        case .builtIn(let scene): return scene.rawValue
        case .custom(let model):  return model.id
        }
    }

    /// Chooses the set a picker's tag names. A tag that names nothing changes nothing.
    mutating func chooseBackdrop(tag: String) {
        if let scene = BackdropScene(rawValue: tag) {
            backdropScene = scene
            backdropCustom = nil
        } else if customBackdrops.contains(where: { $0.id == tag }) {
            backdropCustom = tag
        }
    }

    /// Adds an imported model and chooses it.
    mutating func addBackdrop(_ model: CustomBackdrop) {
        customBackdrops.append(model)
        backdropCustom = model.id
    }

    /// Takes a model out of the list. If it was the chosen one, the built-in set is
    /// used again.
    mutating func removeBackdrop(id: String) {
        customBackdrops.removeAll { $0.id == id }
        if backdropCustom == id { backdropCustom = nil }
    }
}
