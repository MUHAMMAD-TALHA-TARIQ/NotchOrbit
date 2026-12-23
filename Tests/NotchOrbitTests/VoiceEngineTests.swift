import XCTest
@testable import NotchOrbit

final class VoiceRingBufferTests: XCTestCase {
    private func write(_ ring: VoiceRingBuffer, _ values: [Float]) {
        values.withUnsafeBufferPointer { ring.write($0.baseAddress!, count: values.count) }
    }

    private func read(_ ring: VoiceRingBuffer, _ count: Int) -> [Float] {
        var out = [Float](repeating: -1, count: count)
        out.withUnsafeMutableBufferPointer { ring.read(into: $0.baseAddress!, count: count) }
        return out
    }

    func testReadsBackInOrderAndPadsWithSilence() {
        let ring = VoiceRingBuffer(capacity: 8)
        write(ring, [1, 2, 3])
        XCTAssertEqual(read(ring, 5), [1, 2, 3, 0, 0])
        XCTAssertEqual(ring.available, 0)
    }

    func testWrapsAroundTheEndOfItsStorage() {
        let ring = VoiceRingBuffer(capacity: 4)
        write(ring, [1, 2, 3])
        XCTAssertEqual(read(ring, 2), [1, 2])
        write(ring, [4, 5, 6])
        XCTAssertEqual(read(ring, 4), [3, 4, 5, 6])
    }

    func testAFullBufferDropsTheOldestFrames() {
        let ring = VoiceRingBuffer(capacity: 4)
        write(ring, [1, 2, 3])
        write(ring, [4, 5, 6])
        XCTAssertEqual(read(ring, 4), [3, 4, 5, 6])
    }

    func testAWriteLargerThanTheBufferKeepsItsNewestFrames() {
        let ring = VoiceRingBuffer(capacity: 3)
        write(ring, [1, 2, 3, 4, 5])
        XCTAssertEqual(read(ring, 3), [3, 4, 5])
    }

    /// A microphone that runs fast used to fill the buffer and leave the voice a whole
    /// buffer (about 170 ms) late for good. The backlog now falls back to the target.
    func testBacklogIsTrimmedToTheTargetOnceItPassesTheHighWaterMark() {
        let ring = VoiceRingBuffer(capacity: 8192, highWater: 4096, target: 1024)
        let block = [Float](repeating: 0.5, count: 512)
        var worst = 0
        // The microphone delivers 512 frames per callback, the output takes only 500.
        for _ in 0 ..< 2000 {
            write(ring, block)
            worst = max(worst, ring.available)
            _ = read(ring, 500)
        }
        XCTAssertLessThanOrEqual(worst, 4096)
        XCTAssertLessThanOrEqual(ring.available, 4096)
    }

    func testTrimKeepsTheNewestFrames() {
        let ring = VoiceRingBuffer(capacity: 16, highWater: 8, target: 4)
        write(ring, [1, 2, 3, 4, 5, 6])
        write(ring, [7, 8])                 // exactly at the mark: nothing dropped
        XCTAssertEqual(ring.available, 8)
        write(ring, [9, 10])                // past it: down to the target, new frames included
        XCTAssertEqual(ring.available, 4)
        XCTAssertEqual(read(ring, 4), [7, 8, 9, 10])
    }

    func testWithoutMarksOnlyCapacityLimitsTheBacklog() {
        let ring = VoiceRingBuffer(capacity: 8)
        write(ring, [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(ring.available, 7)
    }
}

final class RestartLimiterTests: XCTestCase {
    func testAllowsUpToTheLimitInsideTheWindowThenRefuses() {
        var limiter = RestartLimiter(limit: 3, window: 10)
        XCTAssertTrue(limiter.allow(now: 0))
        XCTAssertTrue(limiter.allow(now: 1))
        XCTAssertTrue(limiter.allow(now: 2))
        XCTAssertFalse(limiter.allow(now: 3))
        XCTAssertFalse(limiter.allow(now: 9.9))
    }

    func testOldRestartsStopCounting() {
        var limiter = RestartLimiter(limit: 2, window: 10)
        XCTAssertTrue(limiter.allow(now: 0))
        XCTAssertTrue(limiter.allow(now: 5))
        XCTAssertFalse(limiter.allow(now: 9))
        XCTAssertTrue(limiter.allow(now: 10.5))   // the restart at 0 has left the window
    }

    func testResetForgetsEverything() {
        var limiter = RestartLimiter(limit: 1, window: 100)
        XCTAssertTrue(limiter.allow(now: 0))
        XCTAssertFalse(limiter.allow(now: 1))
        limiter.reset()
        XCTAssertTrue(limiter.allow(now: 2))
    }
}

final class VoiceHealthTests: XCTestCase {
    func testAdvancingCallbacksAreHealthy() {
        var health = VoiceHealth(sink: 0, source: 0)
        XCTAssertEqual(health.check(sink: 90, source: 90), .healthy)
        XCTAssertEqual(health.check(sink: 180, source: 180), .healthy)
    }

    func testAStoppedPlaybackEngineIsResumed() {
        var health = VoiceHealth(sink: 10, source: 10)
        XCTAssertEqual(health.check(sink: 100, source: 10), .resumePlayback)
        XCTAssertEqual(health.check(sink: 200, source: 50), .healthy)
    }

    func testAMicrophoneQuietForTwoChecksRestartsTheChain() {
        var health = VoiceHealth(sink: 10, source: 10)
        XCTAssertEqual(health.check(sink: 10, source: 100), .healthy)        // one quiet check is tolerated
        XCTAssertEqual(health.check(sink: 10, source: 200), .restartCapture)
        XCTAssertEqual(health.check(sink: 10, source: 300), .healthy)        // counting starts again
    }

    func testOneQuietCheckFollowedByAudioIsForgotten() {
        var health = VoiceHealth(sink: 10, source: 10)
        XCTAssertEqual(health.check(sink: 10, source: 100), .healthy)
        XCTAssertEqual(health.check(sink: 50, source: 200), .healthy)
        XCTAssertEqual(health.check(sink: 50, source: 300), .healthy)
    }
}

final class LockedTests: XCTestCase {
    func testUpdatesFromManyThreadsAreNotLost() {
        let counter = Locked(0)
        DispatchQueue.concurrentPerform(iterations: 2000) { _ in counter.update { $0 += 1 } }
        XCTAssertEqual(counter.get(), 2000)
    }
}
