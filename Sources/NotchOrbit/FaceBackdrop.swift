import CoreVideo
import Foundation
import Metal
import QuartzCore
import SceneKit
import VideoToolbox
import Vision

/// Where the person is in the frame, turned into a smooth camera offset for the set.
///
/// The position comes from the person mask that is already made for the cut-out, so no
/// second detector runs. Time is passed in; nothing here reads a clock.
struct BackdropParallax {
    /// Seconds for the offset to cover about two thirds of the way to a new position.
    static let timeConstant: TimeInterval = 0.25
    /// Share of the sampled mask that must be person before a position is trusted.
    static let minimumCoverage = 0.01
    /// The mask is read on a grid this many pixels apart.
    static let step = 8
    /// Where the top of the head sits in an ordinary framing, on the -1...1 vertical
    /// axis: a quarter of the way down the frame. The vertical position is measured from
    /// here, so the set's camera rests at home for someone sitting normally.
    static let restingTop = 0.5

    private(set) var offset = CGPoint.zero
    private var lastUpdate: TimeInterval?

    /// Where the person is in a one-byte-per-pixel mask (255 = person), as -1...1 on each
    /// axis: x from the centroid of the covered samples, measured from the centre of the
    /// frame (right is positive); y from the top edge of the person, measured from
    /// `restingTop` (up is positive). Nil when too little of the frame is person to say.
    static func locate(in mask: UnsafeRawBufferPointer, width: Int, height: Int, rowBytes: Int) -> CGPoint? {
        guard width > 0, height > 0, rowBytes >= width, mask.count >= (height - 1) * rowBytes + width else { return nil }
        var covered = 0, samples = 0, sumX = 0
        var top: Int?
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                samples += 1
                guard mask[y * rowBytes + x] > 127 else { continue }
                covered += 1
                sumX += x
                if top == nil { top = y }
            }
        }
        guard samples > 0, let top, Double(covered) / Double(samples) >= minimumCoverage else { return nil }
        let centreX = Double(sumX) / Double(covered)
        let topY = 1 - Double(top) / Double(max(1, height - 1)) * 2
        return CGPoint(x: centreX / Double(max(1, width - 1)) * 2 - 1,
                       y: min(1, max(-1, topY - restingTop)))
    }

    /// Moves the offset towards `target` (the centre when nil) and returns it.
    mutating func update(target: CGPoint?, now: TimeInterval) -> CGPoint {
        let goal = target ?? .zero
        let elapsed = lastUpdate.map { max(0, now - $0) } ?? 0
        lastUpdate = now
        let blend = 1 - exp(-elapsed / Self.timeConstant)
        offset.x = min(1, max(-1, offset.x + (goal.x - offset.x) * blend))
        offset.y = min(1, max(-1, offset.y + (goal.y - offset.y) * blend))
        return offset
    }
}

/// What to do about frames the 3D background could not draw.
///
/// The background fails closed: a frame that could not be composited is never replaced
/// by the plain camera frame, because that would show the real room on a call the
/// person believes is hiding it. One bad frame is dropped; failures that go on for
/// `limit` seconds end the session.
struct BackdropFailureRule {
    enum Verdict: Equatable { case send, drop, stop }

    static let limit: TimeInterval = 2

    private var failingSince: TimeInterval?

    mutating func reset() { failingSince = nil }

    mutating func record(success: Bool, now: TimeInterval) -> Verdict {
        guard !success else {
            failingSince = nil
            return .send
        }
        let since = failingSince ?? now
        failingSince = since
        return now - since >= Self.limit ? .stop : .drop
    }
}

/// What a face session needs from the stage that draws the 3D background.
/// `FaceBackdrop` is the real one; tests use one that fails when told to.
protocol BackdropStage: AnyObject {
    func compose(_ pixels: CVPixelBuffer, maxWidth: Double, now: CFTimeInterval) -> CVPixelBuffer?
    /// False when the set could not be changed; the one that was showing stays.
    @discardableResult
    func show(_ choice: BackdropChoice) -> Bool
    func invalidate()
}

/// The 3D background of one face session: whether it is switched on, the stage that
/// draws it, and what becomes of each camera frame.
///
/// While it is on, a camera frame comes out composited or not at all (`outgoing`).
/// The stage is built on `queue`, the queue camera frames are delivered on, so no frame
/// can pass between the switch and the set being ready. Safe to call from any thread.
final class FaceBackdropSession {
    /// What to do with one camera frame.
    enum Outcome {
        /// Encode and send this frame: the camera frame with the background off, the
        /// composited frame with it on.
        case send(CVPixelBuffer)
        /// The background could not be drawn; send nothing for this frame.
        case drop
        /// It has not been drawn for `BackdropFailureRule.limit` seconds; end the session.
        case stop
    }

    private let queue: DispatchQueue
    private let makeStage: (BackdropChoice) -> BackdropStage?
    private let lock = NSLock()
    private var wanted = false
    private var stage: BackdropStage?
    private var rule = BackdropFailureRule()
    /// Counts switches, so a stage that finishes building after the background was
    /// switched off (or on again) is thrown away instead of used.
    private var generation = 0

    init(queue: DispatchQueue, makeStage: @escaping (BackdropChoice) -> BackdropStage? = { FaceBackdrop(choice: $0) }) {
        self.queue = queue
        self.makeStage = makeStage
    }

    var isOn: Bool {
        lock.lock()
        defer { lock.unlock() }
        return wanted
    }

    /// Switches the background on and builds its stage. `done` runs on the main thread
    /// with whether the stage could be built; it does not run if the background was
    /// switched off or on again in the meantime.
    func start(_ choice: BackdropChoice, then done: @escaping (Bool) -> Void) {
        lock.lock()
        wanted = true
        rule.reset()
        generation += 1
        let mine = generation
        lock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            let made = self.makeStage(choice)
            self.lock.lock()
            let current = self.wanted && self.generation == mine
            let replaced = current ? self.stage : nil
            if current {
                self.stage = made
                self.rule.reset()
            }
            self.lock.unlock()
            replaced?.invalidate()
            guard current else {
                made?.invalidate()
                return
            }
            DispatchQueue.main.async { done(made != nil) }
        }
    }

    /// Changes the set, or how an imported model is framed. Queued behind any build
    /// already waiting, so the stage that changes is the one in use. `failed` runs on
    /// the main thread when the stage could not make the change; the stage keeps
    /// drawing the set it had, so the room stays hidden.
    func show(_ choice: BackdropChoice, failed: @escaping () -> Void = {}) {
        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let stage = self.stage
            self.lock.unlock()
            guard let stage, !stage.show(choice) else { return }
            DispatchQueue.main.async(execute: failed)
        }
    }

    /// Switches the background off and frees what its stage holds, on `queue`.
    func stop() {
        lock.lock()
        let old = stage
        stage = nil
        wanted = false
        rule.reset()
        generation += 1
        lock.unlock()
        guard let old else { return }
        queue.async { old.invalidate() }
    }

    /// Decides what goes to the encoder for one camera frame. With the background on
    /// that is the composited frame or nothing: the camera frame is never returned in
    /// its place, because that would show the real room on a call the person believes
    /// is hiding it.
    func outgoing(_ pixels: CVPixelBuffer, maxWidth: Double, now: CFTimeInterval) -> Outcome {
        lock.lock()
        let wanted = self.wanted
        let stage = self.stage
        lock.unlock()
        guard wanted else { return .send(pixels) }
        let frame = stage?.compose(pixels, maxWidth: maxWidth, now: now)
        lock.lock()
        let verdict = rule.record(success: frame != nil, now: now)
        lock.unlock()
        if let frame { return .send(frame) }
        return verdict == .stop ? .stop : .drop
    }
}

/// The 3D background of a Face Transform session: takes a camera frame, cuts the person
/// out with Vision, draws the chosen set with SceneKit and puts the person in front of
/// it. The result is what goes to the face server in place of the camera frame.
///
/// Built when a session starts with the background switched on and released with the
/// session, so nothing here exists otherwise. Not thread-safe by itself: every call is
/// serialised by `lock` (frames arrive on the capture queue; `show` and `invalidate`
/// come from wherever the settings change or the session ends).
final class FaceBackdrop: BackdropStage {
    /// How finely Vision cuts the person out. Measured on an M1 Pro with a 1280 x 720
    /// frame: fast 7.7 ms (256 x 192 mask), balanced 16.4 ms (512 x 384), accurate 53 ms.
    static let maskQuality: VNGeneratePersonSegmentationRequest.QualityLevel = .balanced
    /// Samples per pixel when the set is drawn, so the edges of its shapes are smooth.
    static let sampleCount = 4
    /// Output frames in existence at once: the one being drawn and those the encoder
    /// has not let go of yet.
    static let poolLimit = 3

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let renderer: SCNRenderer
    private let request: VNGeneratePersonSegmentationRequest
    private let sequence = VNSequenceRequestHandler()
    private let lock = NSLock()
    /// Where imported models are kept.
    private let folder: URL

    private var set: BackdropSet
    private var parallax = BackdropParallax()
    private var started: CFTimeInterval?
    private var transfer: VTPixelTransferSession?
    private var pool: CVPixelBufferPool?
    private var person: CVPixelBuffer?
    private var colour: MTLTexture?        // multisampled, resolved into the output frame
    private var depth: MTLTexture?
    private var maskTexture: MTLTexture?
    private var size = (width: 0, height: 0)
    private var failures = 0
    private var lastReport: CFTimeInterval = 0
    /// Milliseconds each of the last frames took, kept only under `NOTCHORBIT_DEBUG`.
    private var timings: [Double] = []
    private static let timingBatch = 60

    /// Nil when this Mac has no Metal device, the shader does not compile, or the
    /// choice is an imported model that cannot be loaded.
    init?(choice: BackdropChoice, device: MTLDevice? = MTLCreateSystemDefaultDevice(),
          folder: URL = CustomBackdropLibrary.folder) {
        guard let device, let queue = device.makeCommandQueue() else {
            NSLog("NotchOrbit: 3D background unavailable: no Metal device")
            return nil
        }
        self.device = device
        self.queue = queue
        do {
            // Compiled at runtime so the build needs no Metal toolchain.
            let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "backdropVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "backdropFragment")
            let target = descriptor.colorAttachments[0]
            target?.pixelFormat = .bgra8Unorm_srgb
            target?.isBlendingEnabled = true
            target?.sourceRGBBlendFactor = .sourceAlpha
            target?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target?.sourceAlphaBlendFactor = .one
            target?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("NotchOrbit: 3D background unavailable: shader setup failed: \(error)")
            return nil
        }
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            NSLog("NotchOrbit: 3D background unavailable: no sampler")
            return nil
        }
        self.sampler = sampler

        guard let set = BackdropSet.make(choice, folder: folder) else {
            NSLog("NotchOrbit: 3D background unavailable: the chosen 3D model could not be loaded")
            return nil
        }
        self.set = set
        self.folder = folder
        renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = set.scene
        renderer.pointOfView = set.camera
        renderer.autoenablesDefaultLighting = false

        request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = Self.maskQuality
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    deinit { invalidate() }

    /// Switches to another set, or reframes the imported model already shown without
    /// reading its file again. The person's position carries over. False when an
    /// imported model could not be loaded: the set that was showing stays, so what is
    /// drawn is still a set and never the room.
    @discardableResult
    func show(_ choice: BackdropChoice) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        // Whatever changes below is committed here, on the thread that made it: the
        // flush before each frame is drawn only covers its own thread.
        defer { SCNTransaction.flush() }
        if case .custom(let model) = choice, set.customID == model.id {
            set.reframe(model)
            return true
        }
        guard let next = BackdropSet.make(choice, folder: folder) else {
            NSLog("NotchOrbit: 3D background: the chosen 3D model could not be loaded; the set stays as it was")
            return false
        }
        set = next
        renderer.scene = next.scene
        renderer.pointOfView = next.camera
        return true
    }

    /// Frees the buffers, textures and the scaler. The stage can be used again; they
    /// are made again on the next frame.
    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        if let transfer { VTPixelTransferSessionInvalidate(transfer) }
        transfer = nil
        pool = nil
        person = nil
        colour = nil
        depth = nil
        maskTexture = nil
        size = (0, 0)
    }

    /// The camera frame with the room replaced by the set, no wider than `maxWidth`
    /// (the size the encoder would have scaled it to). Nil when it could not be drawn;
    /// the caller must not send the camera frame in its place.
    func compose(_ pixels: CVPixelBuffer, maxWidth: Double, now: CFTimeInterval) -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        let began = Debug.enabled ? CACurrentMediaTime() : 0
        do {
            try sequence.perform([request], on: pixels)
        } catch {
            return failed("the person mask could not be made: \(error.localizedDescription)", now: now)
        }
        guard let mask = request.results?.first?.pixelBuffer else {
            return failed("Vision returned no person mask", now: now)
        }
        let frame = draw(pixels, mask: mask, maxWidth: maxWidth, now: now)
        if Debug.enabled, frame != nil { timed((CACurrentMediaTime() - began) * 1000) }
        return frame
    }

    /// The same with the mask given (one byte per pixel, 255 = person), for tests that
    /// must not depend on what Vision makes of a picture.
    func compose(_ pixels: CVPixelBuffer, mask: CVPixelBuffer, maxWidth: Double, now: CFTimeInterval) -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return draw(pixels, mask: mask, maxWidth: maxWidth, now: now)
    }

    // MARK: Drawing

    private func draw(_ pixels: CVPixelBuffer, mask: CVPixelBuffer, maxWidth: Double, now: CFTimeInterval) -> CVPixelBuffer? {
        let wanted = FaceFrameEncoder.outputSize(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels), maxWidth: maxWidth)
        guard wanted.width > 0, prepare(width: Int(wanted.width), height: Int(wanted.height)) else {
            return failed("no buffers for a \(wanted.width) x \(wanted.height) frame", now: now)
        }
        guard let scaled = scale(pixels), let personTexture = texture(of: scaled, renderTarget: false) else {
            return failed("the camera frame could not be scaled", now: now)
        }
        guard let output = makeOutput(), let outputTexture = texture(of: output, renderTarget: true) else {
            return failed("no output frame (\(Self.poolLimit) are still in use)", now: now)
        }
        guard let target = upload(mask) else {
            return failed("the person mask could not be read", now: now)
        }
        guard let commands = queue.makeCommandBuffer(), encodeSet(commands, into: outputTexture, person: target.position, now: now),
              encodePerson(commands, personTexture, mask: target.texture, into: outputTexture) else {
            return failed("the frame could not be encoded for the GPU", now: now)
        }
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error {
            return failed("the GPU rejected the frame: \(error.localizedDescription)", now: now)
        }
        return output
    }

    /// First pass: the set, with its camera moved to follow the person.
    private func encodeSet(_ commands: MTLCommandBuffer, into output: MTLTexture, person: CGPoint?, now: CFTimeInterval) -> Bool {
        guard let colour, let depth else { return false }
        let start = started ?? now
        started = start
        set.advance(to: now - start, offset: parallax.update(target: person, now: now))
        // Without this the renderer never sees what `advance` changed: SceneKit applies
        // a change to the scene when its transaction is committed, and on a queue with
        // no run loop nothing commits it. Every frame then shows the set as it was built.
        SCNTransaction.flush()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colour
        pass.colorAttachments[0].resolveTexture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        renderer.render(atTime: now - start, viewport: CGRect(x: 0, y: 0, width: size.width, height: size.height),
                        commandBuffer: commands, passDescriptor: pass)
        return true
    }

    /// Second pass: the person over the set.
    private func encodePerson(_ commands: MTLCommandBuffer, _ person: MTLTexture, mask: MTLTexture, into output: MTLTexture) -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(person, index: 0)
        encoder.setFragmentTexture(mask, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    /// Makes the buffers and textures for a `width` x `height` frame when the size changes.
    private func prepare(width: Int, height: Int) -> Bool {
        if size.width == width, size.height == height, pool != nil, person != nil, colour != nil, depth != nil { return true }
        size = (0, 0)
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var madePool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &madePool)
        var madePerson: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &madePerson)

        let colourDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        colourDescriptor.textureType = .type2DMultisample
        colourDescriptor.sampleCount = Self.sampleCount
        colourDescriptor.usage = .renderTarget
        colourDescriptor.storageMode = .private
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
        depthDescriptor.textureType = .type2DMultisample
        depthDescriptor.sampleCount = Self.sampleCount
        depthDescriptor.usage = .renderTarget
        depthDescriptor.storageMode = .private

        guard let madePool, let madePerson,
              let madeColour = device.makeTexture(descriptor: colourDescriptor),
              let madeDepth = device.makeTexture(descriptor: depthDescriptor) else { return false }
        pool = madePool
        person = madePerson
        colour = madeColour
        depth = madeDepth
        size = (width, height)
        return true
    }

    /// The camera frame as BGRA at the output size. VideoToolbox converts from whatever
    /// format the camera delivers and scales in the same pass.
    private func scale(_ pixels: CVPixelBuffer) -> CVPixelBuffer? {
        if transfer == nil {
            var made: VTPixelTransferSession?
            guard VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &made) == noErr else { return nil }
            transfer = made
        }
        guard let transfer, let person, VTPixelTransferSessionTransferImage(transfer, from: pixels, to: person) == noErr else { return nil }
        return person
    }

    /// A frame from the pool. Nil when `poolLimit` of them are still in use, so a
    /// consumer that stops letting go of frames cannot grow the pool without end.
    private func makeOutput() -> CVPixelBuffer? {
        guard let pool else { return nil }
        var made: CVPixelBuffer?
        let limit = [kCVPixelBufferPoolAllocationThresholdKey: Self.poolLimit] as CFDictionary
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &made) == kCVReturnSuccess else { return nil }
        return made
    }

    /// The buffer's IOSurface as a texture, without a copy. Read and written as sRGB,
    /// so SceneKit's linear colours and the camera's pixels blend in the same space.
    private func texture(of buffer: CVPixelBuffer, renderTarget: Bool) -> MTLTexture? {
        guard let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: CVPixelBufferGetWidth(buffer),
                                                                  height: CVPixelBufferGetHeight(buffer), mipmapped: false)
        descriptor.usage = renderTarget ? [.renderTarget, .shaderRead] : .shaderRead
        return device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0)
    }

    /// Copies the mask into a texture and reads where the person is from the same bytes.
    private func upload(_ mask: CVPixelBuffer) -> (texture: MTLTexture, position: CGPoint?)? {
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8 else { return nil }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        if maskTexture?.width != width || maskTexture?.height != height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
            descriptor.usage = .shaderRead
            maskTexture = device.makeTexture(descriptor: descriptor)
        }
        guard let maskTexture, CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(mask)
        maskTexture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: rowBytes)
        let bytes = UnsafeRawBufferPointer(start: base, count: rowBytes * height)
        return (maskTexture, BackdropParallax.locate(in: bytes, width: width, height: height, rowBytes: rowBytes))
    }

    /// Counts a frame that could not be drawn and says why at most once a second, so a
    /// run of failures cannot flood the log.
    private func failed(_ reason: String, now: CFTimeInterval) -> CVPixelBuffer? {
        failures += 1
        if now - lastReport >= 1 {
            NSLog("NotchOrbit: 3D background dropped \(failures) frame(s): \(reason)")
            failures = 0
            lastReport = now
        }
        return nil
    }

    /// Under `NOTCHORBIT_DEBUG`: one line per `timingBatch` frames with how long they took.
    private func timed(_ milliseconds: Double) {
        timings.append(milliseconds)
        guard timings.count >= Self.timingBatch else { return }
        let sorted = timings.sorted()
        debugLog("[face] 3D background:", sorted.count, "frames at", "\(size.width)x\(size.height),",
                 String(format: "median %.1f ms, 90th percentile %.1f ms, slowest %.1f ms",
                        sorted[sorted.count / 2], sorted[sorted.count * 9 / 10], sorted[sorted.count - 1]))
        timings.removeAll(keepingCapacity: true)
    }

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    // One triangle that covers the frame.
    vertex VertexOut backdropVertex(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VertexOut out;
        out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        out.uv = float2(p.x, 1.0 - p.y);
        return out;
    }

    // The person over whatever is already in the frame (the set). The mask is smaller
    // than the frame; sampling it with a soft threshold gives the edge its feather.
    fragment float4 backdropFragment(VertexOut in [[stage_in]],
                                     texture2d<float> person [[texture(0)]],
                                     texture2d<float> mask [[texture(1)]],
                                     sampler smooth [[sampler(0)]]) {
        float cover = smoothstep(0.30, 0.70, mask.sample(smooth, in.uv).r);
        return float4(person.sample(smooth, in.uv).rgb, cover);
    }
    """
}
