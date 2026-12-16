@testable import SnapOCR
import SwiftData
import XCTest

final class HistoryPerformanceTests: XCTestCase {
    @MainActor
    func testSearchEncryptedHistory() throws {
        let container = try makeInMemoryModelContainer()
        let history = try HistoryService(modelContainer: container)
        let body = String(repeating: "検索用のテキスト ", count: 20)
        for index in 0..<500 {
            history.addRecord(text: body + String(index), languages: ["ja"])
        }
        // 新しいコンテキストで、表示済みのモデルを再利用せずに復号と検索のコストを測る。
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            do {
                let reopened = try HistoryService(modelContainer: container)
                XCTAssertEqual(reopened.fetchAll(searchText: "499").count, 1)
            } catch {
                XCTFail("暗号化した履歴を開けません: \(error)")
            }
        }
    }
}
