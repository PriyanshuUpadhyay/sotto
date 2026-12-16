import Testing
import Foundation
@testable import Sotto

struct CueSynthesizerTests {
    @Test func backoffAllowsFirstStartAttempt() {
        let backoff = CueEngineBackoff()
        #expect(backoff.shouldAttemptStart(now: 100.0) == true)
        #expect(backoff.consecutiveFailures == 0)
    }

    @Test func backoffDoublesAndCapsAtMaxCooldown() {
        var backoff = CueEngineBackoff(initialCooldown: 15.0, maxCooldown: 60.0)

        backoff.recordFailure(now: 100.0)
        #expect(backoff.consecutiveFailures == 1)
        #expect(backoff.shouldAttemptStart(now: 114.9) == false)
        #expect(backoff.shouldAttemptStart(now: 115.0) == true)

        backoff.recordFailure(now: 120.0)
        #expect(backoff.consecutiveFailures == 2)
        #expect(backoff.shouldAttemptStart(now: 149.9) == false)
        #expect(backoff.shouldAttemptStart(now: 150.0) == true)

        backoff.recordFailure(now: 160.0)
        #expect(backoff.consecutiveFailures == 3)
        #expect(backoff.shouldAttemptStart(now: 219.9) == false)
        #expect(backoff.shouldAttemptStart(now: 220.0) == true)

        // Fourth failure stays capped at maxCooldown (60s)
        backoff.recordFailure(now: 230.0)
        #expect(backoff.shouldAttemptStart(now: 289.9) == false)
        #expect(backoff.shouldAttemptStart(now: 290.0) == true)
    }

    @Test func backoffResetsOnSuccess() {
        var backoff = CueEngineBackoff(initialCooldown: 15.0, maxCooldown: 60.0)
        backoff.recordFailure(now: 100.0)
        backoff.recordFailure(now: 120.0)
        backoff.recordSuccess()

        #expect(backoff.consecutiveFailures == 0)
        #expect(backoff.shouldAttemptStart(now: 121.0) == true)

        // Next failure starts back at initialCooldown (15s), not 60s
        backoff.recordFailure(now: 200.0)
        #expect(backoff.shouldAttemptStart(now: 214.9) == false)
        #expect(backoff.shouldAttemptStart(now: 215.0) == true)
    }

    @Test func backoffClearsImmediatelyOnConfigurationChange() {
        var backoff = CueEngineBackoff(initialCooldown: 15.0, maxCooldown: 60.0)
        backoff.recordFailure(now: 100.0)
        #expect(backoff.shouldAttemptStart(now: 101.0) == false)

        backoff.resetForConfigurationChange()
        #expect(backoff.consecutiveFailures == 0)
        #expect(backoff.shouldAttemptStart(now: 101.0) == true)
    }

    @Test func staleCueDetectionDropsDelayedCues() {
        #expect(CueSynthesizer.isCueFresh(enqueuedAt: 100.0, now: 100.0) == true)
        #expect(CueSynthesizer.isCueFresh(enqueuedAt: 100.0, now: 100.5) == true)
        #expect(CueSynthesizer.isCueFresh(enqueuedAt: 100.0, now: 100.51) == false)
        #expect(CueSynthesizer.isCueFresh(enqueuedAt: 100.0, now: 110.1) == false)
    }
}
