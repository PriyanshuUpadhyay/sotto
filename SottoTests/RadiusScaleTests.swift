import XCTest
@testable import Sotto

final class RadiusScaleTests: XCTestCase {
    // Concentric nesting: an inner surface inset by `padding` from an outer
    // surface should have radius = outer - padding (clamped at 0).
    func testConcentricInner() {
        XCTAssertEqual(Radius.inner(of: Radius.panel, inset: 6), 10)
        XCTAssertEqual(Radius.inner(of: Radius.control, inset: 10), 0) // clamps
    }
}
