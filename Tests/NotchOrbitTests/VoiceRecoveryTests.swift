import XCTest
@testable import NotchOrbit

final class VoiceStallTests: XCTestCase {
    /// A playback engine that still says it is running but has stopped pulling audio
    /// (seen as silence in a call) used to be "resumed" forever, which does nothing to
    /// an engine that is already running. The second stalled check now rebuilds the chain.
    func testPlaybackThatStaysStalledAfterAResumeRebuildsTheChain() {
        var health = VoiceHealth(sink: 10, source: 10)
        XCTAssertEqual(health.check(sink: 100, source: 10), .resumePlayback)
        XCTAssertEqual(health.check(sink: 200, source: 10), .restartPlayback)
        XCTAssertEqual(health.check(sink: 300, source: 10), .resumePlayback)   // counting starts again
    }
}

final class VoiceRecoveryTests: XCTestCase {
    /// With "Use as Mic" on, a failed chain used to stay failed, and a call heard
    /// silence until the feature was switched off and on. It is retried now.
    func testAFailureIsOnlyRetriedWhileACallDependsOnTheVoice() {
        XCTAssertTrue(VoiceRecovery.applies(useAsMicrophone: true))
        XCTAssertFalse(VoiceRecovery.applies(useAsMicrophone: false))
    }

    func testRetriesBackOffAndThenKeepGoingEveryHalfMinute() {
        var recovery = VoiceRecovery()
        XCTAssertEqual((0 ..< 7).map { _ in recovery.nextDelay() }, [2, 4, 8, 15, 30, 30, 30])
    }

    func testAResetStartsTheBackOffAgain() {
        var recovery = VoiceRecovery()
        _ = recovery.nextDelay()
        _ = recovery.nextDelay()
        recovery.reset()
        XCTAssertEqual(recovery.nextDelay(), 2)
    }
}

final class VoiceDynamicsTests: XCTestCase {
    private let rate = 48000.0

    /// A sine of `amplitude` at 220 Hz, `seconds` long.
    private func tone(_ amplitude: Float, seconds: Double = 0.5) -> [Float] {
        (0 ..< Int(rate * seconds)).map { amplitude * sin(2 * .pi * 220 * Float($0) / Float(rate)) }
    }

    private func run(_ dynamics: VoiceDynamics, _ input: [Float], block: Int = 512) -> [Float] {
        var samples = input
        samples.withUnsafeMutableBufferPointer { buffer in
            var offset = 0
            while offset < buffer.count {
                let n = min(block, buffer.count - offset)
                dynamics.process(buffer.baseAddress! + offset, count: n)
                offset += n
            }
        }
        return samples
    }

    private func peak(_ samples: ArraySlice<Float>) -> Float { samples.map(abs).max() ?? 0 }

    func testWithEverythingOffTheSamplesAreUntouched() {
        let input = tone(0.5)
        XCTAssertEqual(run(VoiceDynamics(sampleRate: rate), input), input)
    }

    func testMuteFadesToSilenceAndBack() {
        let dynamics = VoiceDynamics(sampleRate: rate)
        dynamics.configure(.init(muted: true))
        let muted = run(dynamics, tone(0.5))
        XCTAssertLessThan(peak(muted.suffix(12000)), 0.0001)
        dynamics.configure(.init())
        let back = run(dynamics, tone(0.5))
        XCTAssertEqual(peak(back.suffix(12000)), 0.5, accuracy: 0.01)
    }

    func testTheGateCutsQuietNoiseAndLetsSpeechThrough() {
        let dynamics = VoiceDynamics(sampleRate: rate)
        dynamics.configure(.init(gate: true))
        let hiss = run(dynamics, tone(0.003, seconds: 1))       // about −50 dBFS
        XCTAssertLessThan(peak(hiss.suffix(12000)), 0.0002)
        let speech = run(dynamics, tone(0.2))
        XCTAssertEqual(peak(speech.suffix(12000)), 0.2, accuracy: 0.005)
    }

    func testTheGateHoldsOpenAcrossAShortPause() {
        let dynamics = VoiceDynamics(sampleRate: rate)
        dynamics.configure(.init(gate: true))
        _ = run(dynamics, tone(0.2))
        _ = run(dynamics, [Float](repeating: 0, count: Int(rate * 0.1)))   // shorter than the hold
        let next = run(dynamics, tone(0.2, seconds: 0.01))
        XCTAssertGreaterThan(peak(next.prefix(100)), 0.05)                 // no fade-in to wait for
    }

    func testBoostDoublesAQuietVoiceAndNeverClipsALoudOne() {
        let dynamics = VoiceDynamics(sampleRate: rate)
        dynamics.configure(.init(boost: true))
        let quiet = run(dynamics, tone(0.1))
        XCTAssertEqual(peak(quiet.suffix(12000)), 0.2, accuracy: 0.005)
        let loud = run(dynamics, tone(0.9))
        XCTAssertLessThanOrEqual(peak(loud[...]), VoiceDynamics.ceiling + 0.0001)
    }

    func testEveryEffectHasARecipeThatStaysInRange() {
        XCTAssertEqual(VoiceEffect.allCases.count, 15)
        for effect in VoiceEffect.allCases {
            let p = effect.params
            XCTAssertTrue((-2400 ... 2400).contains(p.pitch), effect.rawValue)
            for mix in [p.distortionMix, p.delayMix, p.reverbMix, p.delayFeedback] {
                XCTAssertTrue((0 ... 100).contains(mix), effect.rawValue)
            }
            XCTAssertTrue((0 ... 2).contains(p.delayTime), effect.rawValue)
            if let high = p.highPass, let low = p.lowPass { XCTAssertLessThan(high, low, effect.rawValue) }
            XCTAssertFalse(effect.title.isEmpty)
            XCTAssertFalse(effect.summary.isEmpty)
        }
    }

    func testMuteGateAndBoostComeFromTheMicSettings() {
        var mic = MicSettings()
        XCTAssertEqual(mic.dynamics, VoiceDynamics.Settings())
        mic.muted = true
        mic.noiseGate = true
        mic.boost = true
        XCTAssertEqual(mic.dynamics, VoiceDynamics.Settings(muted: true, gate: true, boost: true))
    }
}
