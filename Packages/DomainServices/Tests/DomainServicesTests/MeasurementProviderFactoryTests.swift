import XCTest
@testable import AppCore
@testable import DomainServices

final class MeasurementProviderFactoryTests: XCTestCase {
    func testFactoryReturnsRoomPlanProviderForLiDARResidential() {
        let factory = DefaultMeasurementProviderFactory(
            capabilities: .init(hasLiDAR: true, supportsRoomPlan: true)
        )

        let provider = factory.makeProvider(for: .residential)

        XCTAssertTrue(provider is RoomPlanProvider)
    }

    func testFactoryReturnsOutdoorProviderForLandscaping() {
        let factory = DefaultMeasurementProviderFactory(
            capabilities: .init(hasLiDAR: false, supportsRoomPlan: false)
        )

        let provider = factory.makeProvider(for: .landscaping)

        XCTAssertTrue(provider is OutdoorVideoProvider)
    }
}
