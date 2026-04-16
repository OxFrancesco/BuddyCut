import XCTest
@testable import BuddyCut

final class EditDecisionListTests: XCTestCase {
    func testMergesOverlappingCutRegions() {
        let list = EditDecisionList(
            totalDuration: 10,
            cutRegions: [
                CutRegion(start: 1, end: 2, source: .silence),
                CutRegion(start: 1.8, end: 3.5, source: .transcript),
                CutRegion(start: 7, end: 8, source: .silence)
            ]
        )

        XCTAssertEqual(list.cutRegions.count, 2)
        XCTAssertEqual(list.cutRegions[0].start, 1, accuracy: 0.001)
        XCTAssertEqual(list.cutRegions[0].end, 3.5, accuracy: 0.001)
        XCTAssertEqual(list.cutRegions[0].source, .transcript)
    }

    func testOutputDurationAndMappings() {
        let list = EditDecisionList(
            totalDuration: 12,
            cutRegions: [
                CutRegion(start: 2, end: 4, source: .silence),
                CutRegion(start: 8, end: 10, source: .transcript)
            ]
        )

        XCTAssertEqual(list.outputDuration, 8, accuracy: 0.001)
        XCTAssertEqual(list.outputTime(forSourceTime: 1), 1, accuracy: 0.001)
        XCTAssertEqual(list.outputTime(forSourceTime: 5), 3, accuracy: 0.001)
        XCTAssertEqual(list.sourceTime(forOutputTime: 6), 8, accuracy: 0.001)
    }
}
