import Darwin
import XCTest
@testable import ScreenMind

final class GraphPerformanceTests: XCTestCase {
    func testFiveThousandCapturesBuildTheGraphWithinBudget() {
        var captures: [Capture] = []
        captures.reserveCapacity(5_000)
        let moment = Date(timeIntervalSince1970: 1_700_000_000)
        for index in 0..<5_000 {
            let recipe = index % 5 == 0
            captures.append(Capture(
                id: "perf-\(index)",
                originalName: "a.png",
                createdAt: moment.addingTimeInterval(Double(index)),
                title: recipe ? "מתכון \(index)" : "הערה \(index)",
                text: recipe ? "מתכון לעוגה \(index)\nקמח\nסוכר" : "הערה שמורה \(index)",
                source: "perf"
            ))
        }
        let before = ResidentMemory.bytes
        let started = Date()
        let model = NeuralGraph.build(from: captures)
        let elapsed = Date().timeIntervalSince(started)
        let used = Int64(ResidentMemory.bytes) - Int64(before)
        XCTAssertEqual(captures.count, 5_000)
        XCTAssertFalse(model.nodes.isEmpty)
        XCTAssertLessThanOrEqual(model.nodes.count, 12)
        XCTAssertLessThan(elapsed, 12, "NeuralGraph.build on 5,000 captures took \(elapsed) seconds and \(used) extra resident bytes")
        XCTAssertLessThan(used, 300_000_000, "resident memory grew by \(used) bytes")
    }
}

enum ResidentMemory {
    static var bytes: UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.resident_size : 0
    }
}
