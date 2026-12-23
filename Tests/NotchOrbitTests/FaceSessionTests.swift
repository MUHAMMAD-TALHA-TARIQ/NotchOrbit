import XCTest
import CoreVideo
import ImageIO
@testable import NotchOrbit

/// What keeps a face session from flooding a slow server or hanging on a dead one.
final class FaceFrameGateTests: XCTestCase {
    /// Offers a camera frame every 1/30 s for `seconds` and returns how many were let through.
    private func offer(_ gate: inout FaceFrameGate, from start: TimeInterval, seconds: TimeInterval,
                       reply: (inout FaceFrameGate, TimeInterval) -> Void = { _, _ in }) -> Int {
        var sent = 0
        for i in 0 ..< Int(seconds * 30) {
            let now = start + Double(i) / 30
            if gate.admit(now: now) { sent += 1 }
            reply(&gate, now)
        }
        return sent
    }

    func testAServerThatAnswersEveryFrameGetsTheFullRate() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        let sent = offer(&gate, from: 0, seconds: 2) { gate, now in if gate.inFlight > 0 { gate.replied(now: now) } }
        XCTAssertEqual(sent, 60)
    }

    func testNoMoreThanTwoFramesWaitForAReply() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        XCTAssertTrue(gate.admit(now: 0.0))
        XCTAssertTrue(gate.admit(now: 0.04))
        XCTAssertFalse(gate.admit(now: 0.08))
        gate.replied(now: 0.1)
        XCTAssertTrue(gate.admit(now: 0.12))
        XCTAssertEqual(gate.inFlight, 2)
    }

    func testFramesCloserThanTheRateLimitAreSkipped() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        XCTAssertTrue(gate.admit(now: 1.0))
        XCTAssertFalse(gate.admit(now: 1.01))
        XCTAssertTrue(gate.admit(now: 1.04))
    }

    /// A 30 fps camera's frames arrive a little early or late; none of them may be
    /// dropped by the rate limit (comparing against exactly 1/30 s dropped about half).
    func testA30FpsCameraWithJitterKeepsEveryFrame() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        var sent = 0
        for i in 0 ..< 90 {
            let jitter = [0.0, -0.002, 0.0015, -0.001][i % 4]
            let now = Double(i) / 30 + jitter
            if gate.admit(now: now) { sent += 1 }
            if gate.inFlight > 0 { gate.replied(now: now + 0.01) }
        }
        XCTAssertEqual(sent, 90)
    }

    func testA60FpsCameraIsHalved() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        var sent = 0
        for i in 0 ..< 120 {
            let now = Double(i) / 60
            if gate.admit(now: now) { sent += 1 }
            if gate.inFlight > 0 { gate.replied(now: now + 0.005) }
        }
        XCTAssertEqual(sent, 60)
    }

    /// The bug: once a server had been silent for 1.5 s, every frame was sent again
    /// (about 30 a second), queueing without limit behind a server that wasn't reading.
    func testAStalledServerIsOnlyProbedNotFlooded() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        let sent = offer(&gate, from: 0, seconds: 30)
        // Two frames, then two more per 1.5 s of silence.
        XCTAssertLessThanOrEqual(sent, 2 + 2 * 20)
        XCTAssertGreaterThanOrEqual(sent, 20)   // it does keep probing, so a recovered server is noticed
        XCTAssertGreaterThan(gate.silence(now: 30), 29)
    }

    func testTheFeedRecoversWhenAStalledServerAnswersAgain() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        _ = offer(&gate, from: 0, seconds: 10)
        let sent = offer(&gate, from: 10, seconds: 2) { gate, now in if gate.inFlight > 0 { gate.replied(now: now) } }
        XCTAssertGreaterThanOrEqual(sent, 58)
        XCTAssertLessThan(gate.silence(now: 12), 0.1)
    }

    func testADroppedFrameFreesItsSlotAndNeverGoesNegative() {
        var gate = FaceFrameGate()
        gate.reset(now: 0)
        gate.dropped()
        XCTAssertEqual(gate.inFlight, 0)
        XCTAssertTrue(gate.admit(now: 0))
        gate.dropped()
        gate.replied(now: 0.1)
        XCTAssertEqual(gate.inFlight, 0)
    }
}

final class FaceSessionWatchdogTests: XCTestCase {
    func testConnectingSessionTimesOut() {
        XCTAssertNil(FaceTransform.stallReason(state: .connecting, sinceOpened: FaceTransform.connectTimeout - 0.1,
                                               serverSilence: 999, cameraSilence: 999))
        XCTAssertNotNil(FaceTransform.stallReason(state: .connecting, sinceOpened: FaceTransform.connectTimeout + 0.1,
                                                  serverSilence: 0, cameraSilence: 0))
    }

    func testLiveSessionEndsWhenTheServerOrTheCameraGoesQuiet() {
        let limit = FaceTransform.stallTimeout
        XCTAssertNil(FaceTransform.stallReason(state: .live, sinceOpened: 3600, serverSilence: limit - 0.1, cameraSilence: limit - 0.1))
        XCTAssertEqual(FaceTransform.stallReason(state: .live, sinceOpened: 3600, serverSilence: limit + 0.1, cameraSilence: 0),
                       "The face server stopped responding, so the session was ended. Start it again when you're ready.")
        XCTAssertEqual(FaceTransform.stallReason(state: .live, sinceOpened: 3600, serverSilence: 0, cameraSilence: limit + 0.1),
                       "The camera stopped delivering frames, so the session was ended.")
    }

    func testIdleAndFailedSessionsAreLeftAlone() {
        XCTAssertNil(FaceTransform.stallReason(state: .idle, sinceOpened: 999, serverSilence: 999, cameraSilence: 999))
        XCTAssertNil(FaceTransform.stallReason(state: .failed("x"), sinceOpened: 999, serverSilence: 999, cameraSilence: 999))
    }
}

final class FaceFrameEncoderTests: XCTestCase {
    private func cameraFrame(width: Int = 1280, height: Int = 720) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &made)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for plane in 0 ..< 2 {
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer, plane)).assumingMemoryBound(to: UInt8.self)
            let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            for y in 0 ..< CVPixelBufferGetHeightOfPlane(buffer, plane) {
                for x in 0 ..< width { base[y * rowBytes + x] = plane == 0 ? UInt8(16 + (x + y) % 200) : 128 }
            }
        }
        return buffer
    }

    private func size(of jpeg: Data) throws -> (Int, Int) {
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (image.width, image.height)
    }

    func testOutputSizeScalesDownKeepsTheShapeAndNeverEnlarges() {
        XCTAssertTrue(FaceFrameEncoder.outputSize(width: 1280, height: 720, maxWidth: 640) == (640, 360))
        XCTAssertTrue(FaceFrameEncoder.outputSize(width: 1280, height: 720, maxWidth: 960) == (960, 540))
        XCTAssertTrue(FaceFrameEncoder.outputSize(width: 1280, height: 720, maxWidth: 1280) == (1280, 720))
        XCTAssertTrue(FaceFrameEncoder.outputSize(width: 640, height: 480, maxWidth: 1280) == (640, 480))
        XCTAssertTrue(FaceFrameEncoder.outputSize(width: 1281, height: 721, maxWidth: 641) == (640, 360))
        XCTAssertTrue(FaceFrameEncoder.outputSize(width: 0, height: 0, maxWidth: 640) == (0, 0))
    }

    func testEncodesACameraFrameAtEachProfileWidth() throws {
        let encoder = FaceFrameEncoder()
        let frame = try cameraFrame()
        for (width, expected) in [(640.0, (640, 360)), (960.0, (960, 540)), (1280.0, (1280, 720))] {
            let jpeg = try XCTUnwrap(encoder.encode(frame, maxWidth: width))
            let decoded = try size(of: jpeg)
            XCTAssertTrue(decoded == expected, "\(decoded) at width \(width)")
        }
    }

    func testKeepsWorkingAfterItsSessionIsReleased() throws {
        let encoder = FaceFrameEncoder()
        let frame = try cameraFrame()
        XCTAssertNotNil(encoder.encode(frame, maxWidth: 640))
        encoder.invalidate()
        encoder.invalidate()
        let jpeg = try XCTUnwrap(encoder.encode(frame, maxWidth: 640))
        XCTAssertTrue(try size(of: jpeg) == (640, 360))
    }

    func testImageIOFallbackProducesTheSameSize() throws {
        let jpeg = try XCTUnwrap(FaceFrameEncoder.imageIOEncode(try cameraFrame(), maxWidth: 640, quality: 0.8))
        XCTAssertTrue(try size(of: jpeg) == (640, 360))
    }
}
