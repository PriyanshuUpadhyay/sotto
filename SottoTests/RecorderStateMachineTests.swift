import XCTest
@testable import Sotto

/// Recorder placement geometry. The cluster-side
/// `ClusterPhase` state machine these tests once pinned was retired with the
/// Constellation HUD (P2 → matte capsule); its phase/chip coverage now lives in
/// the CapsuleState suite. What survives here is provider-agnostic:
///   • `ConstellationLayout` resolves a finite floating anchor
final class RecorderStateMachineTests: XCTestCase {

    // MARK: - Floating placement geometry

    /// The floating recorder resolves a finite, on-screen anchor.
    func test_constellation_floatingPlacementResolvesFiniteAnchor() {
        let floating = ConstellationLayout.resolve(mode: .floating, screenWidth: 1440)
        XCTAssertTrue(floating.anchorX.isFinite && floating.anchorX > 0)
        XCTAssertTrue(floating.anchorY.isFinite && floating.anchorY > 0)
    }
}
