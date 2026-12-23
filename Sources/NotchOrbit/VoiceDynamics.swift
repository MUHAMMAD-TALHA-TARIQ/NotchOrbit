import Foundation

/// Mute, noise gate, boost and a limiter, applied to the microphone samples on the
/// playback engine's render thread before they reach the effect chain.
///
/// `configure` is called from the voice changer's audio queue while `process` runs on
/// the realtime thread. The switches are plain values: a render that reads one a
/// moment late just applies it a buffer later, and every change is faded, so there is
/// no click. With everything off `process` returns without touching the samples.
final class VoiceDynamics {
    struct Settings: Equatable {
        var muted = false
        var gate = false
        var boost = false
    }

    /// Boost is +6 dB.
    static let boostGain: Float = 2
    /// The limiter keeps boosted peaks under −1 dBFS.
    static let ceiling: Float = 0.89
    /// The gate opens above about −38 dBFS and closes below about −44 dBFS.
    static let openThreshold: Float = 0.0126
    static let closeThreshold: Float = 0.0063

    private var settings = Settings()
    private let envelopeDecay: Float
    private let fastStep: Float
    private let gateRelease: Float
    private let limiterRelease: Float
    private let holdFrames: Int

    private var envelope: Float = 0
    private var gateOpen = true
    private var holdLeft = 0
    private var gateGain: Float = 1
    private var muteGain: Float = 1
    private var boostNow: Float = 1
    private var limiterGain: Float = 1

    init(sampleRate: Double) {
        let rate = Float(max(sampleRate, 8000))
        envelopeDecay = exp(-1 / (0.010 * rate))     // level follower falls over ~10 ms
        fastStep = 1 - exp(-1 / (0.004 * rate))      // gate opening, mute and boost fades: ~4 ms
        gateRelease = 1 - exp(-1 / (0.080 * rate))   // gate closing: ~80 ms
        limiterRelease = 1 - exp(-1 / (0.120 * rate))
        holdFrames = Int(0.18 * rate)                // stays open 180 ms after the last sound
    }

    func configure(_ new: Settings) { settings = new }

    /// True once nothing is switched on and every fade has finished.
    private var isIdle: Bool {
        !settings.muted && !settings.gate && !settings.boost
            && gateGain > 0.999 && muteGain > 0.999 && boostNow < 1.001 && limiterGain > 0.999
    }

    func process(_ samples: UnsafeMutablePointer<Float>, count: Int) {
        guard !isIdle else { return }
        let muteTarget: Float = settings.muted ? 0 : 1
        let boostTarget: Float = settings.boost ? Self.boostGain : 1
        let gating = settings.gate
        for i in 0 ..< count {
            let dry = samples[i]
            let magnitude = abs(dry)
            envelope = magnitude > envelope ? magnitude : envelope * envelopeDecay
            if gating {
                if envelope >= Self.openThreshold {
                    gateOpen = true
                    holdLeft = holdFrames
                } else if envelope < Self.closeThreshold {
                    if holdLeft > 0 { holdLeft -= 1 } else { gateOpen = false }
                }
            } else {
                gateOpen = true
            }
            let gateTarget: Float = gateOpen ? 1 : 0
            gateGain += (gateTarget - gateGain) * (gateTarget > gateGain ? fastStep : gateRelease)
            muteGain += (muteTarget - muteGain) * fastStep
            boostNow += (boostTarget - boostNow) * fastStep

            let wet = dry * gateGain * muteGain * boostNow
            let level = abs(wet)
            if level * limiterGain > Self.ceiling {
                limiterGain = Self.ceiling / level
            } else {
                limiterGain += (1 - limiterGain) * limiterRelease
            }
            samples[i] = min(Self.ceiling, max(-Self.ceiling, wet * limiterGain))
        }
    }
}
