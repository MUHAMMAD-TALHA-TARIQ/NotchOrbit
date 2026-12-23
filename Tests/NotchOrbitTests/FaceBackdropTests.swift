import XCTest
import CoreVideo
import Metal
@testable import NotchOrbit

/// Where the set's camera goes as the person moves in the frame.
final class BackdropParallaxTests: XCTestCase {
    private static let width = 512, height = 384

    /// A one-byte-per-pixel mask with a filled rectangle of person in it.
    private func mask(person: CGRect) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: Self.width * Self.height)
        for y in 0 ..< Self.height {
            for x in 0 ..< Self.width where person.contains(CGPoint(x: x, y: y)) { bytes[y * Self.width + x] = 255 }
        }
        return bytes
    }

    private func locate(_ bytes: [UInt8], width: Int = BackdropParallaxTests.width, height: Int = BackdropParallaxTests.height,
                        rowBytes: Int = BackdropParallaxTests.width) -> CGPoint? {
        bytes.withUnsafeBytes { BackdropParallax.locate(in: $0, width: width, height: height, rowBytes: rowBytes) }
    }

    /// Someone in the middle with their head a quarter of the way down: the camera rests.
    func testAPersonSittingNormallyLeavesTheCameraAtHome() throws {
        let position = try XCTUnwrap(locate(mask(person: CGRect(x: 192, y: 96, width: 128, height: 288))))
        XCTAssertEqual(Double(position.x), 0, accuracy: 0.05)
        XCTAssertEqual(Double(position.y), 0, accuracy: 0.05)
    }

    func testMovingLeftRightUpAndDownIsRead() throws {
        let left = try XCTUnwrap(locate(mask(person: CGRect(x: 0, y: 96, width: 128, height: 288))))
        let right = try XCTUnwrap(locate(mask(person: CGRect(x: 384, y: 96, width: 128, height: 288))))
        XCTAssertLessThan(left.x, -0.6)
        XCTAssertGreaterThan(right.x, 0.6)
        let high = try XCTUnwrap(locate(mask(person: CGRect(x: 192, y: 0, width: 128, height: 384))))
        let low = try XCTUnwrap(locate(mask(person: CGRect(x: 192, y: 288, width: 128, height: 96))))
        XCTAssertGreaterThan(high.y, 0.4)
        XCTAssertLessThan(low.y, -0.9)
        XCTAssertGreaterThanOrEqual(low.y, -1)
    }

    func testAnEmptyFrameOrASpeckGivesNoPosition() {
        XCTAssertNil(locate(mask(person: .zero)))
        XCTAssertNil(locate(mask(person: CGRect(x: 256, y: 192, width: 8, height: 8))), "one sample in 3072 is not a person")
    }

    func testAMaskThatDoesNotFitItsDescriptionIsRefused() {
        let bytes = mask(person: CGRect(x: 192, y: 96, width: 128, height: 288))
        XCTAssertNil(locate(bytes, width: 0))
        XCTAssertNil(locate(bytes, height: 0))
        XCTAssertNil(locate(bytes, rowBytes: Self.width - 1), "rows shorter than the width")
        XCTAssertNil(locate(bytes, height: Self.height + 1), "more rows than there are bytes")
    }

    func testTheOffsetEasesTowardsThePersonAndSettles() {
        var parallax = BackdropParallax()
        let target = CGPoint(x: 1, y: -0.5)
        XCTAssertEqual(Double(parallax.update(target: target, now: 10).x), 0, accuracy: 1e-9, "no time has passed yet")
        let first = parallax.update(target: target, now: 10 + BackdropParallax.timeConstant)
        XCTAssertEqual(Double(first.x), 1 - exp(-1), accuracy: 1e-6)
        XCTAssertEqual(Double(first.y), -0.5 * (1 - exp(-1)), accuracy: 1e-6)
        var last = first
        for step in 1 ... 40 { last = parallax.update(target: target, now: 10.25 + Double(step) * 0.1) }
        XCTAssertEqual(Double(last.x), 1, accuracy: 0.001)
        XCTAssertEqual(Double(last.y), -0.5, accuracy: 0.001)
        XCTAssertEqual(parallax.offset, last)
    }

    func testTheOffsetNeverLeavesTheFrame() {
        var parallax = BackdropParallax()
        _ = parallax.update(target: CGPoint(x: 5, y: -5), now: 0)
        let far = parallax.update(target: CGPoint(x: 5, y: -5), now: 60)
        XCTAssertEqual(Double(far.x), 1, accuracy: 1e-9)
        XCTAssertEqual(Double(far.y), -1, accuracy: 1e-9)
    }

    func testWithNobodyInTheFrameTheCameraEasesBackHome() {
        var parallax = BackdropParallax()
        _ = parallax.update(target: CGPoint(x: 1, y: 1), now: 0)
        _ = parallax.update(target: CGPoint(x: 1, y: 1), now: 5)
        let leaving = parallax.update(target: nil, now: 5.1)
        XCTAssertLessThan(leaving.x, 1)
        XCTAssertGreaterThan(leaving.x, 0.5, "it eases, it does not jump")
        let gone = parallax.update(target: nil, now: 10)
        XCTAssertEqual(Double(gone.x), 0, accuracy: 0.001)
        XCTAssertEqual(Double(gone.y), 0, accuracy: 0.001)
    }

    func testATimeThatGoesBackwardsMovesNothing() {
        var parallax = BackdropParallax()
        _ = parallax.update(target: CGPoint(x: 1, y: 0), now: 10)
        let before = parallax.update(target: CGPoint(x: 1, y: 0), now: 10.2)
        XCTAssertEqual(parallax.update(target: CGPoint(x: 1, y: 0), now: 9), before)
    }
}

/// The fail-closed rule: a frame the set could not be drawn for is dropped, and failures
/// that go on end the session, so the real room is never sent in the set's place.
final class BackdropFailureRuleTests: XCTestCase {
    func testAFrameThatWasDrawnIsSent() {
        var rule = BackdropFailureRule()
        XCTAssertEqual(rule.record(success: true, now: 0), .send)
    }

    func testOneFailureDropsOneFrameAndCarriesOn() {
        var rule = BackdropFailureRule()
        XCTAssertEqual(rule.record(success: false, now: 1), .drop)
        XCTAssertEqual(rule.record(success: true, now: 1.1), .send)
    }

    func testFailuresThatGoOnForTheLimitStopTheSession() {
        var rule = BackdropFailureRule()
        let limit = BackdropFailureRule.limit
        XCTAssertEqual(rule.record(success: false, now: 5), .drop)
        XCTAssertEqual(rule.record(success: false, now: 5 + limit - 0.01), .drop, "just under the limit")
        XCTAssertEqual(rule.record(success: false, now: 5 + limit), .stop, "at the limit")
        XCTAssertEqual(rule.record(success: false, now: 5 + limit + 1), .stop, "and it stays stopped")
    }

    func testASuccessStartsTheCountAgain() {
        var rule = BackdropFailureRule()
        let limit = BackdropFailureRule.limit
        XCTAssertEqual(rule.record(success: false, now: 0), .drop)
        XCTAssertEqual(rule.record(success: false, now: limit - 0.1), .drop)
        XCTAssertEqual(rule.record(success: true, now: limit - 0.05), .send)
        XCTAssertEqual(rule.record(success: false, now: limit + 0.5), .drop, "a new run of failures, not the old one")
        XCTAssertEqual(rule.record(success: false, now: limit * 2 + 0.4), .drop)
        XCTAssertEqual(rule.record(success: false, now: limit * 2 + 0.5), .stop)
    }

    func testResetForgetsARunOfFailures() {
        var rule = BackdropFailureRule()
        XCTAssertEqual(rule.record(success: false, now: 0), .drop)
        rule.reset()
        XCTAssertEqual(rule.record(success: false, now: BackdropFailureRule.limit + 1), .drop)
    }
}

/// The stage itself, on made-up frames and masks, so nothing here depends on what
/// Vision makes of a picture. Skipped on a machine with no Metal device.
final class FaceBackdropTests: XCTestCase {
    /// The "camera" is solid magenta, a colour no set draws.
    private static let camera: (b: UInt8, g: UInt8, r: UInt8) = (255, 0, 255)

    private func stage(_ scene: BackdropScene = .studio) throws -> FaceBackdrop {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "this machine has no Metal device")
        return try XCTUnwrap(FaceBackdrop(choice: .builtIn(scene)))
    }

    private func cameraFrame(width: Int = 1280, height: Int = 720) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let pixel = base + y * rowBytes + x * 4
                pixel[0] = Self.camera.b; pixel[1] = Self.camera.g; pixel[2] = Self.camera.r; pixel[3] = 255
            }
        }
        return buffer
    }

    /// A mask that is `value` everywhere: 255 is all person, 0 is nobody.
    private func mask(_ value: UInt8, width: Int = 256, height: Int = 192,
                      format: OSType = kCVPixelFormatType_OneComponent8) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, nil, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        memset(try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)), Int32(value), CVPixelBufferGetBytesPerRow(buffer) * height)
        return buffer
    }

    /// Every sixteenth pixel of a BGRA frame.
    private func sample(_ frame: CVPixelBuffer) throws -> [(b: UInt8, g: UInt8, r: UInt8)] {
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(frame), kCVPixelFormatType_32BGRA)
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(frame)
        var found: [(b: UInt8, g: UInt8, r: UInt8)] = []
        for y in stride(from: 0, to: CVPixelBufferGetHeight(frame), by: 16) {
            for x in stride(from: 0, to: CVPixelBufferGetWidth(frame), by: 16) {
                let pixel = base + y * rowBytes + x * 4
                found.append((pixel[0], pixel[1], pixel[2]))
            }
        }
        return found
    }

    private func isCamera(_ pixel: (b: UInt8, g: UInt8, r: UInt8)) -> Bool {
        pixel.b > 200 && pixel.g < 60 && pixel.r > 200
    }

    /// Where the mask says "person", the camera's own pixels come through unchanged.
    func testAFullMaskKeepsTheCameraPicture() throws {
        let frame = try XCTUnwrap(try stage().compose(try cameraFrame(), mask: try mask(255), maxWidth: 640, now: 0))
        let pixels = try sample(frame)
        XCTAssertFalse(pixels.isEmpty)
        for pixel in pixels {
            XCTAssertEqual(Int(pixel.b), Int(Self.camera.b), accuracy: 2)
            XCTAssertEqual(Int(pixel.g), Int(Self.camera.g), accuracy: 2)
            XCTAssertEqual(Int(pixel.r), Int(Self.camera.r), accuracy: 2)
        }
    }

    /// The privacy property: where the mask says "not a person", nothing of the camera
    /// picture is left, in any set.
    func testAnEmptyMaskLeavesNothingOfTheCameraPicture() throws {
        for scene in BackdropScene.allCases {
            let frame = try XCTUnwrap(try stage(scene).compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 0), "\(scene)")
            let pixels = try sample(frame)
            XCTAssertFalse(pixels.isEmpty)
            XCTAssertFalse(pixels.contains(where: isCamera), "\(scene): camera pixels came through an empty mask")
            XCTAssertGreaterThan(Set(pixels.map { [$0.b, $0.g, $0.r] }).count, 1, "\(scene): the set is a single flat colour")
        }
    }

    /// The frame comes out at the size the encoder would have scaled the camera frame to.
    func testTheFrameIsTheSizeTheEncoderSends() throws {
        let stage = try stage()
        let camera = try cameraFrame()
        for (maxWidth, expected) in [(640.0, (640, 360)), (960.0, (960, 540)), (1280.0, (1280, 720)), (4000.0, (1280, 720))] {
            let frame = try XCTUnwrap(stage.compose(camera, mask: try mask(255), maxWidth: maxWidth, now: 0))
            XCTAssertEqual(CVPixelBufferGetWidth(frame), expected.0, "at \(maxWidth)")
            XCTAssertEqual(CVPixelBufferGetHeight(frame), expected.1, "at \(maxWidth)")
            let wanted = FaceFrameEncoder.outputSize(width: 1280, height: 720, maxWidth: maxWidth)
            XCTAssertEqual(Int32(CVPixelBufferGetWidth(frame)), wanted.width)
        }
    }

    func testAMaskInTheWrongFormatIsRefused() throws {
        let stage = try stage()
        XCTAssertNil(stage.compose(try cameraFrame(), mask: try mask(255, format: kCVPixelFormatType_32BGRA), maxWidth: 640, now: 0))
        XCTAssertNotNil(stage.compose(try cameraFrame(), mask: try mask(255), maxWidth: 640, now: 1), "and the next good frame is drawn")
    }

    /// A consumer that never lets go of frames gets no more than the pool's limit.
    func testNoMoreFramesExistAtOnceThanThePoolAllows() throws {
        let stage = try stage()
        let camera = try cameraFrame(), person = try mask(255)
        var held: [CVPixelBuffer] = []
        for index in 0 ..< FaceBackdrop.poolLimit {
            held.append(try XCTUnwrap(stage.compose(camera, mask: person, maxWidth: 640, now: Double(index))))
        }
        XCTAssertNil(stage.compose(camera, mask: person, maxWidth: 640, now: 10), "one past the limit")
        held.removeAll()
        XCTAssertNotNil(stage.compose(camera, mask: person, maxWidth: 640, now: 11), "frames are drawn again once some are let go")
    }

    func testItWorksAgainAfterItsBuffersAreReleased() throws {
        let stage = try stage()
        XCTAssertNotNil(stage.compose(try cameraFrame(), mask: try mask(255), maxWidth: 640, now: 0))
        stage.invalidate()
        stage.invalidate()
        XCTAssertNotNil(stage.compose(try cameraFrame(), mask: try mask(255), maxWidth: 640, now: 1))
    }

    func testChangingTheSetKeepsDrawing() throws {
        let stage = try stage(.studio)
        XCTAssertNotNil(stage.compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 0))
        stage.show(.builtIn(.orbit))
        let frame = try XCTUnwrap(stage.compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 1))
        XCTAssertFalse(try sample(frame).contains(where: isCamera))
    }

    // MARK: Imported models

    private func stage(showing model: CustomBackdrop, in folder: URL) throws -> FaceBackdrop {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "this machine has no Metal device")
        return try XCTUnwrap(FaceBackdrop(choice: .custom(model), folder: folder))
    }

    /// One frame with nobody in it, as the numbers of its sampled pixels.
    private func picture(of stage: FaceBackdrop, now: CFTimeInterval) throws -> [UInt8] {
        let frame = try XCTUnwrap(stage.compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: now))
        return try sample(frame).flatMap { [$0.b, $0.g, $0.r] }
    }

    /// How many sampled values differ by more than a rounding error.
    private func differences(_ first: [UInt8], _ second: [UInt8]) -> Int {
        XCTAssertEqual(first.count, second.count)
        return zip(first, second).filter { abs(Int($0) - Int($1)) > 8 }.count
    }

    /// Every value of a BGRA frame, for changes too small for `sample` to land on.
    private func everyValue(_ frame: CVPixelBuffer) throws -> [UInt8] {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: base, count: CVPixelBufferGetBytesPerRow(frame) * CVPixelBufferGetHeight(frame)))
    }

    /// A set's motion has to reach the drawn frame, not only the scene's nodes: the
    /// renderer takes in a change to the scene only once it is committed. Before this
    /// was tested, every frame of a session showed the set as it was built.
    func testEveryBuiltInSetMovesInTheDrawnFrame() throws {
        for scene in BackdropScene.allCases {
            let stage = try stage(scene)
            let first = try everyValue(try XCTUnwrap(stage.compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 100)))
            let later = try everyValue(try XCTUnwrap(stage.compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 107)))
            XCTAssertGreaterThan(differences(first, later), 0, "\(scene) stood still for seven seconds")
        }
    }

    /// The same on a queue with no run loop, which is where a session draws.
    func testASetMovesWhenDrawnOnAQueueWithNoRunLoop() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "this machine has no Metal device")
        let camera = try cameraFrame(), nobody = try mask(0)
        var pictures: [[UInt8]] = []
        try DispatchQueue(label: "FaceBackdropTests.capture").sync {
            let stage = try XCTUnwrap(FaceBackdrop(choice: .builtIn(.orbit)))
            for now in [100.0, 107.0] {
                pictures.append(try everyValue(try XCTUnwrap(stage.compose(camera, mask: nobody, maxWidth: 640, now: now))))
            }
        }
        XCTAssertGreaterThan(differences(pictures[0], pictures[1]), 0)
    }

    func testAnImportedModelIsDrawnBehindThePerson() throws {
        let (model, folder) = try BackdropModelFiles.imported()
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let frame = try XCTUnwrap(try stage(showing: model, in: folder).compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 0))
        let pixels = try sample(frame)
        XCTAssertFalse(pixels.contains(where: isCamera), "camera pixels came through an empty mask")
        XCTAssertGreaterThan(Set(pixels.map { [$0.b, $0.g, $0.r] }).count, 1, "the model is a single flat colour")
    }

    func testAnImportedModelsAnimationFollowsTheSessionClock() throws {
        let (model, folder) = try BackdropModelFiles.imported(spinning: true)
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let first = try stage(showing: model, in: folder)
        let atStart = try picture(of: first, now: 10)
        let later = try picture(of: first, now: 10.5)
        XCTAssertGreaterThan(differences(atStart, later), 10, "the model did not move in half a second")
        let second = try stage(showing: model, in: folder)
        XCTAssertEqual(differences(atStart, try picture(of: second, now: 700)), 0,
                       "a session's first frame is the start of the animation, whatever the clock reads")
        XCTAssertEqual(differences(later, try picture(of: second, now: 700.5)), 0, "and it moves at the clock's speed")
    }

    func testAStillModelDoesNotMove() throws {
        let (model, folder) = try BackdropModelFiles.imported()
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let stage = try stage(showing: model, in: folder)
        XCTAssertEqual(differences(try picture(of: stage, now: 0), try picture(of: stage, now: 0.5)), 0)
    }

    func testAStageForAModelThatCannotBeLoadedIsNotBuilt() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "this machine has no Metal device")
        let folder = try BackdropModelFiles.folder()
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        XCTAssertNil(FaceBackdrop(choice: .custom(CustomBackdrop(id: UUID().uuidString, name: "Gone")), folder: folder))
    }

    /// The privacy property for a failed switch: the stage goes on drawing the set it
    /// had, and nothing of the camera picture shows.
    func testAFailedSwitchKeepsTheSetThatWasShowing() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "this machine has no Metal device")
        let folder = try BackdropModelFiles.folder()
        addTeardownBlock { try BackdropModelFiles.discard(folder) }
        let stage = try XCTUnwrap(FaceBackdrop(choice: .builtIn(.skyline), folder: folder))
        // A second Skyline stage that nothing happens to, to compare with. The pictures
        // are taken at a later time than the first frame, because the renderer does not
        // take in a change to the scene until its clock moves.
        let untouched = try XCTUnwrap(FaceBackdrop(choice: .builtIn(.skyline), folder: folder))
        XCTAssertEqual(differences(try picture(of: stage, now: 0), try picture(of: untouched, now: 0)), 0)
        XCTAssertFalse(stage.show(.custom(CustomBackdrop(id: UUID().uuidString, name: "Gone"))))
        let frame = try XCTUnwrap(stage.compose(try cameraFrame(), mask: try mask(0), maxWidth: 640, now: 1))
        XCTAssertFalse(try sample(frame).contains(where: isCamera))
        XCTAssertEqual(differences(try picture(of: stage, now: 2), try picture(of: untouched, now: 2)), 0, "still the Skyline set")
        XCTAssertTrue(stage.show(.builtIn(.orbit)), "a set that can be shown still is")
        XCTAssertGreaterThan(differences(try picture(of: stage, now: 3), try picture(of: untouched, now: 3)), 10, "and is what is drawn")
    }

    func testMovingASliderReframesWithoutReadingTheFileAgain() throws {
        let (model, folder) = try BackdropModelFiles.imported()
        let stage = try stage(showing: model, in: folder)
        let before = try picture(of: stage, now: 0)
        try BackdropModelFiles.discard(folder) // reading the file again would now fail
        var closer = model
        closer.zoom = 3
        XCTAssertTrue(stage.show(.custom(closer)))
        // A still model looks the same at any time, so a later frame differs only by the
        // zoom. Later, because the renderer does not take in a change to the scene until
        // its clock moves.
        XCTAssertGreaterThan(differences(before, try picture(of: stage, now: 0.5)), 10, "the picture did not change")
    }
}

/// A stage that draws what it is told to, for the session's tests.
private final class FakeStage: BackdropStage {
    var fails = false
    var refusesToShow = false
    private(set) var shown: [BackdropChoice] = []
    private(set) var invalidated = 0
    let output: CVPixelBuffer

    init(output: CVPixelBuffer) { self.output = output }

    func compose(_ pixels: CVPixelBuffer, maxWidth: Double, now: CFTimeInterval) -> CVPixelBuffer? { fails ? nil : output }
    func show(_ choice: BackdropChoice) -> Bool {
        shown.append(choice)
        return !refusesToShow
    }
    func invalidate() { invalidated += 1 }
}

/// One face session's 3D background: switching it on and off, and what becomes of each
/// camera frame. The stage is a fake, so every failure can be produced on demand.
final class FaceBackdropSessionTests: XCTestCase {
    private let queue = DispatchQueue(label: "FaceBackdropSessionTests")
    private var stages: [FakeStage] = []

    private func buffer() throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 36, kCVPixelFormatType_32BGRA, nil, &made)
        return try XCTUnwrap(made)
    }

    /// A session whose stages are fakes, kept in `stages` in the order they were built.
    private func session() -> FaceBackdropSession {
        FaceBackdropSession(queue: queue) { [unowned self] _ in
            guard let output = try? self.buffer() else { return nil }
            let stage = FakeStage(output: output)
            self.stages.append(stage)
            return stage
        }
    }

    /// Runs what the session queued, then what it sent on to the main thread.
    private func settle() {
        queue.sync {}
        let reached = expectation(description: "the main thread caught up")
        DispatchQueue.main.async { reached.fulfill() }
        wait(for: [reached], timeout: 2)
    }

    private func sent(_ outcome: FaceBackdropSession.Outcome) -> CVPixelBuffer? {
        if case .send(let frame) = outcome { return frame }
        return nil
    }

    private func name(_ outcome: FaceBackdropSession.Outcome) -> String {
        switch outcome {
        case .send: return "send"
        case .drop: return "drop"
        case .stop: return "stop"
        }
    }

    func testWithTheBackgroundOffTheCameraFrameGoesOutAsItIs() throws {
        let session = FaceBackdropSession(queue: queue) { _ in
            XCTFail("no stage is built while the background is off")
            return nil
        }
        let camera = try buffer()
        XCTAssertFalse(session.isOn)
        XCTAssertTrue(sent(session.outgoing(camera, maxWidth: 640, now: 0)) === camera)
    }

    func testSwitchedOnTheCompositedFrameGoesOutInsteadOfTheCameraFrame() throws {
        let session = session()
        var built: Bool?
        session.start(.builtIn(.studio)) { built = $0 }
        settle()
        XCTAssertEqual(built, true)
        XCTAssertTrue(session.isOn)
        let camera = try buffer()
        let out = try XCTUnwrap(sent(session.outgoing(camera, maxWidth: 640, now: 0)))
        XCTAssertTrue(out === stages[0].output)
        XCTAssertFalse(out === camera)
    }

    /// Fail closed, at the start: a stage that cannot be built is reported, and no
    /// camera frame goes out in the meantime.
    func testAStageThatCannotBeBuiltIsReportedAndNothingGoesOut() throws {
        let session = FaceBackdropSession(queue: queue) { _ in nil }
        var built: Bool?
        session.start(.builtIn(.studio)) { built = $0 }
        settle()
        XCTAssertEqual(built, false)
        XCTAssertEqual(name(session.outgoing(try buffer(), maxWidth: 640, now: 0)), "drop")
    }

    /// Fail closed, during a session: a frame the stage could not draw is dropped, never
    /// replaced by the camera frame, and failures that go on end the session.
    func testAFrameThatCannotBeDrawnIsDroppedThenTheSessionIsStopped() throws {
        let session = session()
        session.start(.builtIn(.studio)) { _ in }
        settle()
        let camera = try buffer()
        let limit = BackdropFailureRule.limit
        stages[0].fails = true
        XCTAssertEqual(name(session.outgoing(camera, maxWidth: 640, now: 10)), "drop")
        XCTAssertEqual(name(session.outgoing(camera, maxWidth: 640, now: 10 + limit - 0.01)), "drop")
        XCTAssertEqual(name(session.outgoing(camera, maxWidth: 640, now: 10 + limit)), "stop")
        stages[0].fails = false
        XCTAssertTrue(sent(session.outgoing(camera, maxWidth: 640, now: 10 + limit + 0.1)) === stages[0].output)
        stages[0].fails = true
        XCTAssertEqual(name(session.outgoing(camera, maxWidth: 640, now: 10 + limit + 0.2)), "drop", "a success starts the count again")
    }

    func testSwitchingOffFreesTheStageAndTheCameraFrameGoesOutAgain() throws {
        let session = session()
        session.start(.builtIn(.studio)) { _ in }
        settle()
        session.stop()
        settle()
        XCTAssertFalse(session.isOn)
        XCTAssertEqual(stages[0].invalidated, 1)
        let camera = try buffer()
        XCTAssertTrue(sent(session.outgoing(camera, maxWidth: 640, now: 0)) === camera)
    }

    func testChangingTheSetReachesTheStage() {
        let session = session()
        session.start(.builtIn(.studio)) { _ in }
        settle()
        session.show(.builtIn(.orbit))
        settle()
        XCTAssertEqual(stages[0].shown, [.builtIn(.orbit)])
    }

    /// A change of set made while the stage is still being built must not be lost.
    func testAChangeOfSetQueuedBehindABuildReachesTheNewStage() {
        let session = session()
        queue.suspend()
        session.start(.builtIn(.studio)) { _ in }
        session.show(.builtIn(.skyline))
        queue.resume()
        settle()
        XCTAssertEqual(stages.count, 1)
        XCTAssertEqual(stages[0].shown, [.builtIn(.skyline)])
    }

    func testSwitchedOffBeforeTheStageIsBuiltItIsThrownAway() throws {
        let session = session()
        var reported = false
        queue.suspend()
        session.start(.builtIn(.studio)) { _ in reported = true }
        session.stop()
        queue.resume()
        settle()
        XCTAssertFalse(reported, "nobody is told about a stage that is no longer wanted")
        XCTAssertFalse(session.isOn)
        XCTAssertEqual(stages.count, 1)
        XCTAssertEqual(stages[0].invalidated, 1)
        let camera = try buffer()
        XCTAssertTrue(sent(session.outgoing(camera, maxWidth: 640, now: 0)) === camera)
    }

    func testSwitchedOnTwiceOnlyTheLastStageIsUsed() throws {
        let session = session()
        var first: Bool?, second: Bool?
        queue.suspend()
        session.start(.builtIn(.studio)) { first = $0 }
        session.start(.builtIn(.orbit)) { second = $0 }
        queue.resume()
        settle()
        XCTAssertNil(first)
        XCTAssertEqual(second, true)
        XCTAssertEqual(stages.count, 2)
        XCTAssertEqual(stages[0].invalidated, 1)
        XCTAssertEqual(stages[1].invalidated, 0)
        XCTAssertTrue(sent(session.outgoing(try buffer(), maxWidth: 640, now: 0)) === stages[1].output)
    }

    func testAFailedChangeOfSetIsReportedAndTheStageKept() {
        let session = session()
        session.start(.builtIn(.studio)) { _ in }
        settle()
        stages[0].refusesToShow = true
        var failures = 0
        session.show(.builtIn(.orbit)) { failures += 1 }
        settle()
        XCTAssertEqual(failures, 1)
        XCTAssertEqual(stages.count, 1)
        XCTAssertEqual(stages[0].invalidated, 0, "the stage goes on drawing")
        XCTAssertTrue(session.isOn)

        stages[0].refusesToShow = false
        session.show(.builtIn(.skyline)) { failures += 1 }
        settle()
        XCTAssertEqual(failures, 1, "a change that worked reports nothing")
    }
}
