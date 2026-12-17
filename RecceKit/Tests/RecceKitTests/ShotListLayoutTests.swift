import XCTest
@testable import RecceKit

/// Same checks as Android's ShotListLayoutTests.
final class ShotListLayoutTests: XCTestCase {
    func testFitKeepsShapeWithoutBars() {
        for a in [2.39, 1.85, 16.0 / 9, 4.0 / 3, 1.0, 0.75] {
            let s = ShotListLayout.fit(aspect: a, maxWidth: 250, maxHeight: 170)
            XCTAssertEqual(s.width / s.height, a, accuracy: 1e-9)
            XCTAssertTrue(s.width <= 250 + 1e-9 && s.height <= 170 + 1e-9)
            XCTAssertTrue(s.width >= 250 - 1e-9 || s.height >= 170 - 1e-9)
        }
        XCTAssertEqual(ShotListLayout.fit(aspect: 2.39, maxWidth: 250, maxHeight: 170).width, 250, accuracy: 1e-9)
        XCTAssertEqual(ShotListLayout.fit(aspect: 0.75, maxWidth: 250, maxHeight: 170).height, 170, accuracy: 1e-9)
    }

    func testCardsNeverSplit() {
        let heights: [Double] = [150, 190, 120, 200, 180, 90, 210]
        let pages = ShotListLayout.paginate(heights, firstPage: 500, otherPages: 760)
        XCTAssertEqual(pages.flatMap { $0 }, Array(heights.indices))
        for (p, idx) in pages.enumerated() {
            let space = p == 0 ? 500.0 : 760.0
            XCTAssertLessThanOrEqual(idx.reduce(0) { $0 + heights[$1] }, space + 1e-9, "page \(p)")
        }
        for p in 0..<(pages.count - 1) {
            let space = p == 0 ? 500.0 : 760.0
            XCTAssertGreaterThan(pages[p].reduce(0) { $0 + heights[$1] } + heights[pages[p + 1][0]], space)
        }
    }

    func testOversizedAndEmpty() {
        XCTAssertEqual(ShotListLayout.paginate([100, 900, 100], firstPage: 500, otherPages: 760), [[0], [1], [2]])
        XCTAssertEqual(ShotListLayout.paginate([], firstPage: 500, otherPages: 760), [[]])
        XCTAssertEqual(ShotListLayout.paginate([600], firstPage: 500, otherPages: 760), [[], [0]])
    }
}
