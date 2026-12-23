import AppKit
import SceneKit

/// The built-in 3D sets a Face Transform session can show behind the person.
enum BackdropScene: String, Codable, CaseIterable, Identifiable {
    case studio, skyline, orbit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .studio:  return "Studio"
        case .skyline: return "Skyline"
        case .orbit:   return "Orbit"
        }
    }
}

/// One built set: a SceneKit scene, its camera, and whatever in it moves.
///
/// Everything is made in code from primitives, lights and pictures drawn here, so the
/// bundle carries no models or images. Motion is a function of the time passed to
/// `advance(to:offset:)`, not of SceneKit's own clock, so a set moves at the same speed
/// whatever the session's frame rate is and looks the same every time it is built.
final class BackdropSet {
    let scene = SCNScene()
    let camera = SCNNode()

    /// Where the camera rests.
    private var home: SCNVector3
    /// How far the camera travels from `home`, in scene units, when the person is at
    /// the edge of the frame.
    private var travel: CGSize
    private var movers: [(TimeInterval) -> Void] = []
    /// The id of the imported model this set shows; nil for a built-in set.
    private(set) var customID: String?
    /// An imported model's node, which Turn rotates; nil for a built-in set.
    private var turntable: SCNNode?
    /// An imported model's size once scaled; nil for a built-in set.
    private var modelBox: (width: Double, height: Double, depth: Double)?

    init(_ kind: BackdropScene) {
        camera.camera = SCNCamera()
        scene.rootNode.addChildNode(camera)
        switch kind {
        case .studio:
            home = SCNVector3(0, 1.5, 4.2)
            travel = CGSize(width: 0.45, height: 0.2)
            buildStudio()
        case .skyline:
            home = SCNVector3(0, 7, 12)
            travel = CGSize(width: 1.4, height: 0.5)
            buildSkyline()
        case .orbit:
            home = SCNVector3(0, 0, 5)
            travel = CGSize(width: 0.7, height: 0.4)
            buildOrbit()
        }
        advance(to: 0, offset: .zero)
    }

    /// Moves the set to `time` seconds and the camera to `offset`, where each axis runs
    /// from -1 to 1 (the person at the left or bottom edge of the frame, to the right or top).
    func advance(to time: TimeInterval, offset: CGPoint) {
        camera.position = SCNVector3(home.x + CGFloat(offset.x) * travel.width,
                                     home.y + CGFloat(offset.y) * travel.height,
                                     home.z)
        for move in movers { move(time) }
    }

    // MARK: Imported models

    /// The set for a choice. Nil when an imported model's file cannot be found or read.
    static func make(_ choice: BackdropChoice, folder: URL = CustomBackdropLibrary.folder) -> BackdropSet? {
        switch choice {
        case .builtIn(let scene):
            return BackdropSet(scene)
        case .custom(let model):
            guard let url = CustomBackdropLibrary.url(for: model.id, in: folder) else { return nil }
            return BackdropSet(custom: model, url: url)
        }
    }

    /// An imported model, from its file. Nil when the file does not load or holds
    /// nothing to draw.
    convenience init?(custom model: CustomBackdrop, url: URL) {
        // Why the reader refused the file does not change what happens next: there is
        // no set, and the caller says so.
        guard let loaded = try? SCNScene(url: url, options: nil) else { return nil }
        self.init(custom: model, scene: loaded)
    }

    /// An imported model, from a scene already read. The scene's nodes are moved into
    /// this set, so `loaded` is left empty.
    ///
    /// What the file contributes is its shapes, materials, lights, background and
    /// animation. Its cameras are never looked through. Its sound is never heard,
    /// because SceneKit's USD reader does not load sound: nothing here strips it, and
    /// `CustomBackdropSetTests.testSoundInAFileIsNotLoaded` fails if that changes. The
    /// model is scaled so its longest side is `BackdropFraming.modelSize`, and stood on
    /// the ground with its middle over the origin, so every model is framed the same
    /// way whatever units it was made in.
    init?(custom model: CustomBackdrop, scene loaded: SCNScene) {
        let content = SCNNode()
        for child in loaded.rootNode.childNodes { content.addChildNode(child) }
        let facts = BackdropModelFacts(of: content)
        guard facts.drawable else { return nil }
        let (low, high) = content.boundingBox
        let scale = BackdropFraming.modelSize / facts.largestSide
        content.scale = SCNVector3(scale, scale, scale)
        content.position = SCNVector3(-Double(low.x + high.x) / 2 * scale, -Double(low.y) * scale, -Double(low.z + high.z) / 2 * scale)
        let turntable = SCNNode()
        turntable.addChildNode(content)
        self.turntable = turntable
        modelBox = (Double(high.x - low.x) * scale, Double(high.y - low.y) * scale, Double(high.z - low.z) * scale)
        customID = model.id
        home = SCNVector3Zero
        travel = .zero

        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = CGFloat(BackdropFraming.fieldOfView)
        camera.camera?.zNear = 0.05
        camera.camera?.zFar = 400
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(turntable)

        furnish(like: loaded, lit: facts.hasLight)
        Self.loopAnimations(under: content)
        reframe(model)
    }

    /// Gives an imported model something to stand in front of and something to be lit
    /// by: the file's own background, lighting environment and lights where it has
    /// them, ours where it has none.
    private func furnish(like loaded: SCNScene, lit: Bool) {
        if let own = loaded.background.contents {
            scene.background.contents = own
        } else {
            scene.background.contents = BackdropPaint.backdrop() ?? NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.11, alpha: 1)
        }
        // Physically based materials take their light from this; with nothing here they
        // come out black.
        scene.lightingEnvironment.contents = loaded.lightingEnvironment.contents ?? BackdropPaint.softbox()
        guard !lit else { return }
        scene.rootNode.addChildNode(Self.light(.ambient, NSColor(calibratedWhite: 1, alpha: 1), 300))
        let key = Self.light(.directional, NSColor(calibratedWhite: 1, alpha: 1), 800)
        key.eulerAngles = SCNVector3(-CGFloat.pi / 3.2, CGFloat.pi / 5, 0)
        scene.rootNode.addChildNode(key)
    }

    /// Sets every animation under `content` to repeat for ever. The renderer plays them
    /// from the time it is given, so they keep the session's clock like the built-in
    /// sets do.
    private static func loopAnimations(under content: SCNNode) {
        content.enumerateHierarchy { node, _ in
            for key in node.animationKeys {
                guard let player = node.animationPlayer(forKey: key) else { continue }
                player.animation.repeatCount = .infinity
                player.animation.usesSceneTimeBase = false
                player.play()
            }
        }
    }

    /// Applies an imported model's Zoom, Turn and Height. Does nothing for a built-in set.
    func reframe(_ model: CustomBackdrop) {
        guard let turntable, let modelBox else { return }
        let framing = BackdropFraming(width: modelBox.width, height: modelBox.height, depth: modelBox.depth,
                                      zoom: model.zoom, turn: model.turn, lift: model.height)
        turntable.eulerAngles.y = CGFloat(framing.turn)
        home = SCNVector3(0, framing.eyeHeight, framing.distance)
        travel = framing.travel
        camera.position = home
    }

    // MARK: Studio

    /// A softly lit room: a back wall, a floor, a shelf with a few objects, two panels
    /// nearer the camera and a lamp. The key light drifts slowly.
    private func buildStudio() {
        scene.background.contents = NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.12, alpha: 1)
        camera.camera?.fieldOfView = 48

        let wall = SCNNode(geometry: SCNPlane(width: 30, height: 12))
        wall.geometry?.firstMaterial = Self.matte(NSColor(calibratedRed: 0.62, green: 0.60, blue: 0.57, alpha: 1))
        wall.position = SCNVector3(0, 4, -7)
        scene.rootNode.addChildNode(wall)

        let floor = SCNNode(geometry: SCNPlane(width: 30, height: 30))
        floor.geometry?.firstMaterial = Self.matte(NSColor(calibratedRed: 0.33, green: 0.29, blue: 0.26, alpha: 1))
        floor.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(floor)

        let shelf = Self.box(3.2, 0.08, 0.6, NSColor(calibratedRed: 0.36, green: 0.25, blue: 0.17, alpha: 1))
        shelf.position = SCNVector3(-2.6, 2.1, -6.6)
        scene.rootNode.addChildNode(shelf)
        let books: [(x: CGFloat, height: CGFloat, colour: NSColor)] = [
            (-3.7, 0.62, NSColor(calibratedRed: 0.72, green: 0.26, blue: 0.22, alpha: 1)),
            (-3.5, 0.54, NSColor(calibratedRed: 0.20, green: 0.38, blue: 0.56, alpha: 1)),
            (-3.3, 0.66, NSColor(calibratedRed: 0.85, green: 0.72, blue: 0.38, alpha: 1)),
            (-3.1, 0.50, NSColor(calibratedRed: 0.24, green: 0.46, blue: 0.36, alpha: 1)),
        ]
        for book in books {
            let node = Self.box(0.16, book.height, 0.42, book.colour)
            node.position = SCNVector3(book.x, 2.14 + book.height / 2, -6.6)
            scene.rootNode.addChildNode(node)
        }
        let globe = SCNNode(geometry: SCNSphere(radius: 0.3))
        globe.geometry?.firstMaterial = Self.matte(NSColor(calibratedRed: 0.80, green: 0.78, blue: 0.74, alpha: 1))
        globe.position = SCNVector3(-1.7, 2.44, -6.6)
        scene.rootNode.addChildNode(globe)

        let panels: [(x: CGFloat, z: CGFloat, colour: NSColor)] = [
            (4.4, -4.6, NSColor(calibratedRed: 0.28, green: 0.33, blue: 0.40, alpha: 1)),
            (-5.2, -3.2, NSColor(calibratedRed: 0.42, green: 0.36, blue: 0.31, alpha: 1)),
        ]
        for panel in panels {
            let node = Self.box(1.6, 3.6, 0.12, panel.colour)
            node.position = SCNVector3(panel.x, 1.8, panel.z)
            scene.rootNode.addChildNode(node)
        }

        let stand = SCNNode(geometry: SCNCylinder(radius: 0.03, height: 2.2))
        stand.geometry?.firstMaterial = Self.matte(NSColor(calibratedWhite: 0.15, alpha: 1))
        stand.position = SCNVector3(2.6, 1.1, -5.6)
        scene.rootNode.addChildNode(stand)
        let shade = SCNNode(geometry: SCNSphere(radius: 0.26))
        shade.geometry?.firstMaterial = Self.glowing(NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.62, alpha: 1))
        shade.position = SCNVector3(2.6, 2.3, -5.6)
        scene.rootNode.addChildNode(shade)
        let lamp = Self.light(.omni, NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.62, alpha: 1), 420)
        lamp.position = SCNVector3(2.6, 2.3, -5.2)
        scene.rootNode.addChildNode(lamp)

        scene.rootNode.addChildNode(Self.light(.ambient, NSColor(calibratedWhite: 1, alpha: 1), 380))
        let key = Self.light(.omni, NSColor(calibratedRed: 1.0, green: 0.97, blue: 0.92, alpha: 1), 900)
        scene.rootNode.addChildNode(key)
        movers.append { time in
            key.position = SCNVector3(CGFloat(sin(time * 0.21)) * 2.4, 4.6, 1.5 + CGFloat(cos(time * 0.13)) * 0.8)
        }
    }

    // MARK: Skyline

    /// A city at night: three rows of buildings with lit windows, beacons that blink,
    /// and one light crossing the sky.
    private func buildSkyline() {
        scene.background.contents = BackdropPaint.sky() ?? NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.14, alpha: 1)
        scene.fogColor = NSColor(calibratedRed: 0.10, green: 0.08, blue: 0.20, alpha: 1)
        scene.fogStartDistance = 26
        scene.fogEndDistance = 70
        camera.camera?.fieldOfView = 52
        camera.camera?.zFar = 200
        camera.eulerAngles.x = 0.05

        let ground = SCNNode(geometry: SCNPlane(width: 240, height: 240))
        ground.geometry?.firstMaterial = Self.matte(NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.04, alpha: 1))
        ground.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(ground)

        var random = SeededGenerator(seed: 41)
        let windows = BackdropPaint.windows(seed: 7)
        var beacons: [(node: SCNNode, phase: Double)] = []
        for row in 0 ..< 3 {
            let depth = -10 - CGFloat(row) * 13
            let brightness = 1.0 - CGFloat(row) * 0.28
            var x = -34 - CGFloat(row) * 6
            while x < 34 + CGFloat(row) * 6 {
                let width = CGFloat.random(in: 2.2 ... 4.6, using: &random)
                let height = CGFloat.random(in: 5 ... 13, using: &random) + CGFloat(row) * 5
                let building = SCNNode(geometry: SCNBox(width: width, height: height, length: width, chamferRadius: 0))
                building.geometry?.firstMaterial = Self.building(windows, across: width / 1.6, up: height / 1.6, brightness: brightness)
                building.position = SCNVector3(x + width / 2, height / 2, depth + CGFloat.random(in: -1.5 ... 1.5, using: &random))
                scene.rootNode.addChildNode(building)
                if height > 14 + CGFloat(row) * 4 {
                    let beacon = SCNNode(geometry: SCNSphere(radius: 0.14))
                    beacon.geometry?.firstMaterial = Self.glowing(NSColor(calibratedRed: 1, green: 0.15, blue: 0.1, alpha: 1))
                    beacon.position = SCNVector3(building.position.x, height + 0.3, building.position.z)
                    scene.rootNode.addChildNode(beacon)
                    beacons.append((beacon, Double.random(in: 0 ..< 2 * .pi, using: &random)))
                }
                x += width + CGFloat.random(in: 0.3 ... 1.4, using: &random)
            }
        }
        movers.append { time in
            for beacon in beacons {
                beacon.node.geometry?.firstMaterial?.emission.intensity = CGFloat(0.5 + 0.5 * sin(time * 1.9 + beacon.phase))
            }
        }

        let plane = SCNNode(geometry: SCNSphere(radius: 0.1))
        plane.geometry?.firstMaterial = Self.glowing(.white)
        scene.rootNode.addChildNode(plane)
        movers.append { time in
            let along = time.truncatingRemainder(dividingBy: 48) / 48
            plane.position = SCNVector3(-46 + CGFloat(along) * 92, 24 + CGFloat(along) * 4, -40)
        }

        scene.rootNode.addChildNode(Self.light(.ambient, NSColor(calibratedRed: 0.55, green: 0.6, blue: 1, alpha: 1), 160))
    }

    // MARK: Orbit

    /// Space: a banded planet turning slowly, its ring, a moon in orbit, and stars.
    private func buildOrbit() {
        scene.background.contents = BackdropPaint.stars(seed: 23) ?? NSColor.black
        camera.camera?.fieldOfView = 46

        let planet = SCNNode(geometry: SCNSphere(radius: 3))
        (planet.geometry as? SCNSphere)?.segmentCount = 64
        let surface = Self.matte(.white)
        surface.diffuse.contents = BackdropPaint.bands(seed: 5) ?? NSColor(calibratedRed: 0.8, green: 0.62, blue: 0.44, alpha: 1)
        planet.geometry?.firstMaterial = surface
        planet.position = SCNVector3(2.8, -0.6, -9)
        planet.eulerAngles.z = 0.32
        scene.rootNode.addChildNode(planet)

        let ring = SCNNode(geometry: SCNTube(innerRadius: 3.9, outerRadius: 5.4, height: 0.01))
        let dust = Self.matte(NSColor(calibratedRed: 0.86, green: 0.78, blue: 0.64, alpha: 1))
        dust.transparency = 0.45
        dust.isDoubleSided = true
        ring.geometry?.firstMaterial = dust
        planet.addChildNode(ring)

        let pivot = SCNNode()
        pivot.position = planet.position
        pivot.eulerAngles.x = 0.4
        scene.rootNode.addChildNode(pivot)
        let moon = SCNNode(geometry: SCNSphere(radius: 0.34))
        moon.geometry?.firstMaterial = Self.matte(NSColor(calibratedWhite: 0.72, alpha: 1))
        moon.position = SCNVector3(6.6, 0, 0)
        pivot.addChildNode(moon)

        let sun = Self.light(.directional, NSColor(calibratedRed: 1, green: 0.96, blue: 0.9, alpha: 1), 1300)
        sun.eulerAngles = SCNVector3(-0.25, -1.05, 0)
        scene.rootNode.addChildNode(sun)
        scene.rootNode.addChildNode(Self.light(.ambient, NSColor(calibratedRed: 0.6, green: 0.7, blue: 1, alpha: 1), 70))

        movers.append { time in
            planet.eulerAngles.y = CGFloat(time * 0.05)
            pivot.eulerAngles.y = CGFloat(time * 2 * .pi / 70)
        }
    }

    // MARK: Parts

    private static func matte(_ colour: NSColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = colour
        return material
    }

    /// A surface that shines by itself and ignores the lights.
    private static func glowing(_ colour: NSColor) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = NSColor.black
        material.emission.contents = colour
        return material
    }

    /// A dark tower whose windows are the `windows` picture, repeated to fit its size.
    private static func building(_ windows: CGImage?, across: CGFloat, up: CGFloat, brightness: CGFloat) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = NSColor(calibratedRed: 0.03, green: 0.03, blue: 0.06, alpha: 1)
        material.emission.contents = windows
        material.emission.intensity = brightness
        material.emission.wrapS = .repeat
        material.emission.wrapT = .repeat
        material.emission.contentsTransform = SCNMatrix4MakeScale(max(1, across.rounded()) / 4, max(1, up.rounded()) / 4, 1)
        return material
    }

    private static func box(_ width: CGFloat, _ height: CGFloat, _ length: CGFloat, _ colour: NSColor) -> SCNNode {
        let node = SCNNode(geometry: SCNBox(width: width, height: height, length: length, chamferRadius: 0.01))
        node.geometry?.firstMaterial = matte(colour)
        return node
    }

    private static func light(_ type: SCNLight.LightType, _ colour: NSColor, _ intensity: CGFloat) -> SCNNode {
        let node = SCNNode()
        let light = SCNLight()
        light.type = type
        light.color = colour
        light.intensity = intensity
        node.light = light
        return node
    }
}

/// Random numbers that come out the same on every run (SplitMix64), so a set built
/// today looks like the one built yesterday.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The pictures the sets use, drawn here instead of shipped as files.
enum BackdropPaint {
    /// Nil only when a small bitmap cannot be made; the set then shows a plain colour.
    private static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            NSLog("NotchOrbit: 3D background: no \(width) x \(height) bitmap for a set's picture")
            return nil
        }
        body(context)
        return context.makeImage()
    }

    /// Night sky: deep blue overhead, a purple glow at the horizon.
    static func sky() -> CGImage? {
        draw(width: 16, height: 256) { context in
            let colours = [CGColor(red: 0.30, green: 0.16, blue: 0.36, alpha: 1),
                           CGColor(red: 0.07, green: 0.07, blue: 0.20, alpha: 1),
                           CGColor(red: 0.01, green: 0.01, blue: 0.05, alpha: 1)] as CFArray
            guard let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colours, locations: [0, 0.45, 1]) else { return }
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
        }
    }

    /// What stands behind an imported model that brings no background of its own: dark,
    /// a little lighter towards the top.
    static func backdrop() -> CGImage? {
        vertical(bottom: CGColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1), top: CGColor(red: 0.16, green: 0.17, blue: 0.22, alpha: 1))
    }

    /// What lights an imported model's physically based materials when the file brings
    /// no lighting environment: pale above, grey below, like a softbox overhead.
    static func softbox() -> CGImage? {
        vertical(bottom: CGColor(red: 0.30, green: 0.30, blue: 0.30, alpha: 1), top: CGColor(red: 0.90, green: 0.90, blue: 0.90, alpha: 1))
    }

    private static func vertical(bottom: CGColor, top: CGColor) -> CGImage? {
        draw(width: 16, height: 256) { context in
            guard let gradient = CGGradient(colorsSpace: context.colorSpace, colors: [bottom, top] as CFArray, locations: [0, 1]) else { return }
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
        }
    }

    /// A 4 x 4 block of windows, some lit in warm or cool white, the rest dark.
    static func windows(seed: UInt64) -> CGImage? {
        var random = SeededGenerator(seed: seed)
        return draw(width: 64, height: 64) { context in
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            for row in 0 ..< 4 {
                for column in 0 ..< 4 where Double.random(in: 0 ..< 1, using: &random) < 0.42 {
                    let warm = Bool.random(using: &random)
                    let level = CGFloat.random(in: 0.45 ... 1, using: &random)
                    context.setFillColor(CGColor(red: level, green: level * (warm ? 0.82 : 0.95), blue: level * (warm ? 0.5 : 1), alpha: 1))
                    context.fill(CGRect(x: column * 16 + 4, y: row * 16 + 4, width: 8, height: 9))
                }
            }
        }
    }

    /// Stars of different brightness on black.
    static func stars(seed: UInt64) -> CGImage? {
        var random = SeededGenerator(seed: seed)
        return draw(width: 1024, height: 576) { context in
            context.setFillColor(CGColor(red: 0.005, green: 0.006, blue: 0.02, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 576))
            for _ in 0 ..< 420 {
                let level = CGFloat.random(in: 0.25 ... 1, using: &random)
                let size = CGFloat.random(in: 0.6 ... 1.9, using: &random)
                context.setFillColor(CGColor(red: level, green: level, blue: min(1, level * 1.1), alpha: 1))
                context.fillEllipse(in: CGRect(x: CGFloat.random(in: 0 ..< 1024, using: &random),
                                               y: CGFloat.random(in: 0 ..< 576, using: &random), width: size, height: size))
            }
        }
    }

    /// The planet's surface: horizontal bands in sand, rust and cream.
    static func bands(seed: UInt64) -> CGImage? {
        var random = SeededGenerator(seed: seed)
        return draw(width: 8, height: 256) { context in
            var y = 0
            while y < 256 {
                let thickness = Int.random(in: 6 ... 30, using: &random)
                let tone = CGFloat.random(in: 0 ... 1, using: &random)
                context.setFillColor(CGColor(red: 0.62 + 0.3 * tone, green: 0.42 + 0.36 * tone, blue: 0.26 + 0.34 * tone, alpha: 1))
                context.fill(CGRect(x: 0, y: y, width: 8, height: thickness))
                y += thickness
            }
        }
    }
}
