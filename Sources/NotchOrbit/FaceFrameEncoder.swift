import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import VideoToolbox

/// Decides which camera frames go to the face server, so a slow or stalled server is
/// never sent more than it can take. At most `maxInFlight` frames wait for a reply and
/// at most `maxRate` are sent per second.
///
/// A reply that never comes (a frame the server dropped) must not stall the feed, so
/// after `stallTimeout` without any reply the in-flight count is cleared. That clearing
/// is itself rate-limited: a server that has stopped answering altogether gets one
/// small probe burst per timeout, not a frame every 33 ms piling up in the socket.
struct FaceFrameGate {
    var maxInFlight = 2
    var maxRate: Double = 30
    var stallTimeout: TimeInterval = 1.5

    private(set) var inFlight = 0
    private var lastSend: TimeInterval = -.infinity
    private var lastReply: TimeInterval = -.infinity
    private var lastStallReset: TimeInterval = -.infinity

    /// Starts counting from `now` (the server just accepted the session).
    mutating func reset(now: TimeInterval) {
        inFlight = 0
        lastSend = -.infinity
        lastReply = now
        lastStallReset = -.infinity
    }

    /// Whether a frame captured at `now` may be sent. Counts it as in flight when it may.
    mutating func admit(now: TimeInterval) -> Bool {
        if inFlight >= maxInFlight {
            guard now - max(lastReply, lastStallReset) > stallTimeout else { return false }
            inFlight = 0
            lastStallReset = now
        }
        // A 30 fps camera delivers frames 33.3 ms apart give or take a little; comparing
        // against exactly 1/30 s threw away every frame that arrived a hair early (about
        // half of them). The slack still halves a 60 fps camera.
        guard now - lastSend >= 0.8 / maxRate else { return false }
        lastSend = now
        inFlight += 1
        return true
    }

    /// A reply arrived for one frame.
    mutating func replied(now: TimeInterval) {
        inFlight = max(0, inFlight - 1)
        lastReply = now
    }

    /// A frame that was admitted won't get a reply (it couldn't be encoded or decoded).
    mutating func dropped() {
        inFlight = max(0, inFlight - 1)
    }

    /// Seconds since the server last answered.
    func silence(now: TimeInterval) -> TimeInterval { now - lastReply }
}

/// Camera frame → JPEG no wider than the profile's send width.
///
/// VideoToolbox's JPEG encoder scales and compresses the pixel buffer in one pass:
/// measured on an M-series Mac with a 1280×720 camera frame it takes 3.2–3.9 ms where
/// the previous route (pixel buffer → CGImage → ImageIO) took 7.8–11.3 ms. ImageIO
/// stays as the fallback for a buffer the encoder refuses. Not thread-safe by itself:
/// calls are serialised by `lock` (frames arrive on the capture queue; `invalidate`
/// comes from wherever the session ends).
final class FaceFrameEncoder {
    private var session: VTCompressionSession?
    private var sessionSize = (width: Int32(0), height: Int32(0))
    private let lock = NSLock()
    private let quality: Double

    init(quality: Double = 0.8) {
        self.quality = quality
    }

    deinit { invalidate() }

    /// Size a `width` × `height` frame is sent at: never enlarged, even dimensions.
    static func outputSize(width: Int, height: Int, maxWidth: Double) -> (width: Int32, height: Int32) {
        guard width > 0, height > 0 else { return (0, 0) }
        let w = max(2, min(width, Int(maxWidth.rounded())) / 2 * 2)
        let h = max(2, Int((Double(height) * Double(w) / Double(width) / 2).rounded()) * 2)
        return (Int32(w), Int32(h))
    }

    func encode(_ pixels: CVPixelBuffer, maxWidth: Double) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return hardwareEncode(pixels, maxWidth: maxWidth) ?? Self.imageIOEncode(pixels, maxWidth: maxWidth, quality: quality)
    }

    /// Releases the encoder session (a session holds scaler and encoder state).
    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        if let session { VTCompressionSessionInvalidate(session) }
        session = nil
    }

    private func hardwareEncode(_ pixels: CVPixelBuffer, maxWidth: Double) -> Data? {
        let size = Self.outputSize(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels), maxWidth: maxWidth)
        guard size.width > 0 else { return nil }
        if session == nil || size != sessionSize {
            if let session { VTCompressionSessionInvalidate(session) }
            session = nil
            var made: VTCompressionSession?
            let status = VTCompressionSessionCreate(allocator: nil, width: size.width, height: size.height,
                                                    codecType: kCMVideoCodecType_JPEG, encoderSpecification: nil,
                                                    imageBufferAttributes: nil, compressedDataAllocator: nil,
                                                    outputCallback: nil, refcon: nil, compressionSessionOut: &made)
            guard status == noErr, let made else { return nil }
            VTSessionSetProperty(made, key: kVTCompressionPropertyKey_Quality, value: quality as CFNumber)
            VTSessionSetProperty(made, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            session = made
            sessionSize = size
        }
        guard let session else { return nil }
        var jpeg: Data?
        let status = VTCompressionSessionEncodeFrame(session, imageBuffer: pixels,
                                                     presentationTimeStamp: CMTime(value: 0, timescale: 30), duration: .invalid,
                                                     frameProperties: nil, infoFlagsOut: nil) { status, _, sample in
            guard status == noErr, let sample, let block = CMSampleBufferGetDataBuffer(sample) else { return }
            let length = CMBlockBufferGetDataLength(block)
            guard length > 0 else { return }
            var data = Data(count: length)
            let copied = data.withUnsafeMutableBytes { bytes -> OSStatus in
                guard let base = bytes.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
            }
            if copied == noErr { jpeg = data }
        }
        guard status == noErr else { return nil }
        // The frame is delivered to the handler above before this returns.
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        return jpeg
    }

    /// Pixel buffer → CGImage → ImageIO. (Core Image did the same job but left about
    /// 10 MB of GPU state behind after a session.)
    static func imageIOEncode(_ pixels: CVPixelBuffer, maxWidth: Double, quality: Double) -> Data? {
        var converted: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &converted)
        guard let image = converted else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if Double(image.width) > maxWidth { options[kCGImageDestinationImageMaxPixelSize] = Int(maxWidth) }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

private func != (a: (width: Int32, height: Int32), b: (width: Int32, height: Int32)) -> Bool {
    a.width != b.width || a.height != b.height
}
