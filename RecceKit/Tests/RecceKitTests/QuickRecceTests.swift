import XCTest
@testable import RecceKit

/// Same checks as Android's BmdTests.quickRecce.
final class QuickRecceTests: XCTestCase {
    func testQuickRecceChoices() {
        XCTAssertEqual(QuickRecce.genericLenses.filter { !$0.isZoom }.count, 7)
        XCTAssertEqual(FocalOptions.focals(Catalog.lens(id: "generic_prime_35")!), QuickRecce.primeFocals)
        XCTAssertEqual(QuickRecce.lens(for: .prime, last: nil).id, "generic_prime_35")
        XCTAssertEqual(QuickRecce.lens(for: .zoom, last: Catalog.lens(id: "generic_prime_35")).id, QuickRecce.genericZoomId)
        XCTAssertTrue(QuickRecce.lens(for: .anamorphic, last: nil).isAnamorphic)
        XCTAssertEqual(QuickRecce.nearestFocal(Catalog.lens(id: "generic_prime_50")!, wanted: 33), 35, accuracy: 0.01)
        XCTAssertEqual(QuickRecce.shortName(Catalog.camera(id: "bmpcc_6k_pro")!), "Pocket 6K Pro")
        for c in QuickRecce.quickCameras { XCTAssertNotNil(Catalog.camera(id: c.id), c.id) }
        for f in QuickRecce.frames { XCTAssertTrue(ShotPresets.aspectRatios.contains(f), f) }
        // A kind keeps the last lens of that kind.
        let zoom = Catalog.lenses.first { $0.isZoom && $0.manufacturer != QuickRecce.generic }!
        XCTAssertEqual(QuickRecce.lens(for: .zoom, last: zoom).id, zoom.id)
        XCTAssertEqual(QuickRecce.setName(Catalog.lens(id: "generic_prime_18")!), "Any prime set · 14–135mm")
    }
}
