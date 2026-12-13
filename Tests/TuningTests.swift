import XCTest
@testable import PullTimerMac

final class TuningTests: XCTestCase {
    /// 項目の名前は重ならない(「値をすべてコピー」で区別できる)
    func testFieldKeysAreUnique() {
        let keys = Tuning.fields.map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count)
    }

    /// 初期値は、どれもスライダーの範囲の中
    func testDefaultsAreInRange() {
        let tuning = Tuning()
        for field in Tuning.fields {
            guard case .number(let path, let range, _) = field.value else { continue }
            XCTAssertTrue(range.contains(tuning[keyPath: path]), field.key)
        }
        for skin in Skin.animals {
            let values = tuning.skin(skin)
            for field in SkinTuning.fields {
                XCTAssertTrue(field.range.contains(values[keyPath: field.path]), "\(skin).\(field.key)")
            }
        }
    }

    /// 「値をすべてコピー」には、どの項目も "名前: 値" の形で入る
    func testSummaryHasEveryField() {
        let tuning = Tuning()
        let summary = tuning.summary
        for field in Tuning.fields {
            XCTAssertTrue(summary.contains("\(field.key): \(field.text(of: tuning))"), field.key)
        }
        XCTAssertTrue(summary.contains("cat.runSize: "))
    }
}
