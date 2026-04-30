import XCTest
@testable import AppCore

final class HardwareGuardTests: XCTestCase {
    private let sut = HardwareGuard()

    func testLiDARCommercialRoutesToRoomPlan() {
        let route = sut.route(
            for: .commercial,
            capabilities: .init(hasLiDAR: true, supportsRoomPlan: true)
        )

        XCTAssertEqual(route, .roomPlan)
    }

    func testNonLiDARResidentialRoutesToVideo() {
        let route = sut.route(
            for: .residential,
            capabilities: .init(hasLiDAR: false, supportsRoomPlan: false)
        )

        XCTAssertEqual(route, .videoWalkthrough)
    }

    func testLandscapingAlwaysRoutesToOutdoorVideo() {
        let route = sut.route(
            for: .landscaping,
            capabilities: .init(hasLiDAR: true, supportsRoomPlan: true)
        )

        XCTAssertEqual(route, .outdoorVideoWithGPS)
    }
}
