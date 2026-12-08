import XCTest
import SwiftUI
@testable import Sotto

final class MatteTokenTests: XCTestCase {
    func testMotionReduceMotionBypass() {
        // Normal motion returns the animation; reduceMotion returns nil so
        // .animation(_, value:) becomes an instant cut.
        XCTAssertNotNil(Motion.breathe(reduceMotion: false))
        XCTAssertNil(Motion.breathe(reduceMotion: true))
        // Motion mirrors MotionTokens (spec §4.3) rather than carrying its own
        // copy of each duration.
        XCTAssertEqual(Motion.breatheDuration, MotionTokens.breatheDuration, accuracy: 0.001)
        XCTAssertEqual(Motion.recordPulse, MotionTokens.pulseDuration, accuracy: 0.001)
        XCTAssertEqual(Motion.processSweep, MotionTokens.sweepDuration, accuracy: 0.001)
        XCTAssertEqual(Motion.commitHold, MotionTokens.committedHold, accuracy: 0.001)
    }
}
