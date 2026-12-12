import XCTest
@testable import SystemOverview

final class SystemMetricsTests: XCTestCase {
    func testPageSizesAndIndependentSystemCounters() {
        for pageSize: UInt64 in [4096, 16384] {
            let pages = SystemMetrics.Pages(internalPages: 20, purgeable: 4, wired: 8,
                                            compressed: 2, pageSize: pageSize)
            let sample = SystemMetrics(diskTotal: 1000, diskFree: 150, physical: 1_048_576,
                                       pages: pages, swap: (12, 100), load: [2.25, 1, 0.75])
            XCTAssertEqual(sample.memoryUsed, 26 * Int64(pageSize))
            XCTAssertEqual(sample.memoryTotal, 1_048_576)
            XCTAssertEqual(sample.swapUsed, 12)
            XCTAssertEqual(sample.diskFree, 150)
            XCTAssertEqual(sample.diskTotal, 1000)
            XCTAssertEqual(sample.load, [2.25, 1, 0.75])
        }
    }

    func testUnavailableCountersRemainUnknown() {
        let sample = SystemMetrics(diskTotal: nil, diskFree: nil, physical: 0, pages: nil, swap: nil, load: nil)
        XCTAssertNil(sample.memoryTotal)
        XCTAssertNil(sample.memoryUsed)
        XCTAssertNil(sample.diskTotal)
        XCTAssertNil(sample.diskFree)
        XCTAssertNil(sample.swapUsed)
        XCTAssertNil(sample.load)
    }

    func testMeasuredZeroIsDistinctFromUnavailable() {
        let sample = SystemMetrics(diskTotal: 100, diskFree: 0, physical: 1024, pages: nil,
                                   swap: (0, 0), load: [0, 0, 0])
        XCTAssertEqual(sample.diskFree, 0)
        XCTAssertEqual(sample.swapUsed, 0)
        XCTAssertEqual(sample.load, [0, 0, 0])
        XCTAssertEqual(sample.memoryTotal, 1024)
        XCTAssertNil(sample.memoryUsed)
    }

    func testRejectsInconsistentInputsAndOverflow() {
        for values: [Double] in [[1, 2], [1, .nan, 2], [.infinity, 2, 3], [-1, 2, 3]] {
            let sample = SystemMetrics(diskTotal: 100, diskFree: 101, physical: .max,
                                       pages: nil, swap: (11, 10), load: values)
            XCTAssertNil(sample.load)
            XCTAssertNil(sample.diskFree)
            XCTAssertNil(sample.swapUsed)
            XCTAssertNil(sample.memoryTotal)
        }
        let invalid: [SystemMetrics.Pages] = [
            .init(internalPages: 2, purgeable: 3, wired: 1, compressed: 1, pageSize: 4096),
            .init(internalPages: 2, purgeable: 0, wired: 1, compressed: 1, pageSize: 0),
            .init(internalPages: 2, purgeable: 0, wired: 1, compressed: 1, pageSize: .max),
            .init(internalPages: 2, purgeable: 0, wired: 1, compressed: 1, pageSize: 4096)
        ]
        for pages in invalid { XCTAssertNil(pages.usedBytes(total: 8192)) }
    }
}
