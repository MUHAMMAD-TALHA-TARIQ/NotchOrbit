import Accelerate
import AVFoundation
import CoreGraphics
@preconcurrency import ScreenCaptureKit

/// The sound of chosen apps (a video in a browser, music, a game), for the voice changer
/// to put through its effects along with the voice. It is mixed to mono and written
/// into a ring buffer that the effect chain's source adds to the microphone's.
///
/// The audio comes from ScreenCaptureKit, under the Screen Recording permission, with a
/// filter that includes only the chosen apps, so nothing else the Mac plays (the other
/// side of a call, for one) is picked up. Nothing is recorded or kept.
final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let sampleRate: Double = 48000
    static let deniedMessage = "NotchOrbit needs Screen Recording access to hear an app's sound. Allow it in System Settings › Privacy & Security › Screen & System Audio Recording, then reopen NotchOrbit."

    private let ring: VoiceRingBuffer
    private let bundleIDs: Set<String>
    private let counter: () -> Void
    private let queue = DispatchQueue(label: "NotchOrbit.voice.appSound", qos: .userInteractive)
    private var stream: SCStream?
    private var stopped = false
    private var mono: [Float] = []
    private static var askedForAccess = false

    /// Called (on any queue) when the system ends the stream: sleep, a display change.
    var onStop: (() -> Void)?
    private(set) var isRunning = false

    init(ring: VoiceRingBuffer, bundleIDs: [String], counter: @escaping () -> Void = {}) {
        self.bundleIDs = Set(bundleIDs)
        self.ring = ring
        self.counter = counter
    }

    /// Starts listening. `completion` gets nil, or what went wrong, on any queue.
    func start(completion: @escaping (String?) -> Void) {
        guard CGPreflightScreenCaptureAccess() else {
            // macOS shows its prompt once; after that only System Settings can change it.
            if !Self.askedForAccess {
                Self.askedForAccess = true
                CGRequestScreenCaptureAccess()
            }
            return completion(Self.deniedMessage)
        }
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let display = content.displays.first else { return completion("No display to take the apps' sound from.") }
                let apps = content.applications.filter { bundleIDs.contains($0.bundleIdentifier) }
                // None of the chosen apps is open: nothing to listen to yet. The voice
                // changer starts this again when one of them launches.
                guard !apps.isEmpty else { return completion(nil) }
                let config = SCStreamConfiguration()
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
                config.sampleRate = Int(Self.sampleRate)
                config.channelCount = 2
                // A stream cannot be audio-only, so ask for the least video possible.
                config.width = 2
                config.height = 2
                config.minimumFrameInterval = CMTime(value: 10, timescale: 1)
                config.showsCursor = false
                let stream = SCStream(filter: SCContentFilter(display: display, including: apps, exceptingWindows: []),
                                      configuration: config, delegate: self)
                try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                // Unhandled video frames are logged as dropped; take them and ignore them.
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await stream.startCapture()
                queue.async { [self] in
                    if stopped {
                        stream.stopCapture { _ in }
                    } else {
                        self.stream = stream
                        isRunning = true
                    }
                    completion(nil)
                }
            } catch {
                completion("Couldn't listen to the apps' sound: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            isRunning = false
            let stream = self.stream
            self.stream = nil
            stream?.stopCapture { _ in }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        debugLog("[debug] app sound: stream stopped:", error.localizedDescription)
        queue.async { [self] in
            guard self.stream === stream else { return }
            self.stream = nil
            isRunning = false
            if !stopped { onStop?() }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid,
              let format = sampleBuffer.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else { return }
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let channels = Int(format.mChannelsPerFrame)
        let frames = sampleBuffer.numSamples
        guard frames > 0, channels > 0 else { return }
        if mono.count < frames { mono = [Float](repeating: 0, count: frames) }
        try? sampleBuffer.withAudioBufferList { list, _ in
            let buffers = list.compactMap { buffer -> UnsafeBufferPointer<Float>? in
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return nil }
                return UnsafeBufferPointer(start: data, count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            }
            Self.mixToMono(buffers, interleaved: interleaved, channels: channels, frames: frames, into: &mono)
        }
        counter()
        mono.withUnsafeBufferPointer { ring.write($0.baseAddress!, count: frames) }
    }

    /// Averages every channel into the first `frames` values of `mono`. `buffers` is one
    /// buffer of interleaved samples, or one buffer per channel.
    static func mixToMono(_ buffers: [UnsafeBufferPointer<Float>], interleaved: Bool, channels: Int, frames: Int, into mono: inout [Float]) {
        guard frames > 0, mono.count >= frames else { return }
        vDSP_vclr(&mono, 1, vDSP_Length(frames))
        var mixed = 0
        for buffer in buffers {
            guard let data = buffer.baseAddress else { continue }
            if interleaved {
                guard buffer.count >= frames * channels else { continue }
                for channel in 0 ..< channels {
                    vDSP_vadd(mono, 1, data + channel, vDSP_Stride(channels), &mono, 1, vDSP_Length(frames))
                    mixed += 1
                }
            } else {
                guard buffer.count >= frames else { continue }
                vDSP_vadd(mono, 1, data, 1, &mono, 1, vDSP_Length(frames))
                mixed += 1
            }
        }
        guard mixed > 1 else { return }
        var gain = 1 / Float(mixed)
        vDSP_vsmul(mono, 1, &gain, &mono, 1, vDSP_Length(frames))
    }
}
