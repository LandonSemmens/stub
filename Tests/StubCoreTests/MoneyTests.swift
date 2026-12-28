import XCTest
@testable import StubCore

final class MoneyTests: XCTestCase {
    func testText() {
        XCTAssertEqual(Money.text(123450), "$1,234.50")
        XCTAssertEqual(Money.text(5), "$0.05")
        XCTAssertEqual(Money.text(123456789), "$1,234,567.89")
        XCTAssertEqual(Money.plain(4480), "44.80")
    }
    func testParse() {
        XCTAssertEqual(Money.parse("$1,234.50"), 123450)
        XCTAssertEqual(Money.parse("44.8"), 4480)
        XCTAssertEqual(Money.parse("18"), 1800)
        XCTAssertEqual(Money.parse(".5"), 50)
        XCTAssertNil(Money.parse("12.345"))
        XCTAssertNil(Money.parse("abc"))
        XCTAssertNil(Money.parse(""))
    }
    func testShareRoundsToNearestCent() {
        XCTAssertEqual(Money.share(4480, percent: 50), 2240)
        XCTAssertEqual(Money.share(1001, percent: 50), 501)
        XCTAssertEqual(Money.share(8500, percent: 70), 5950)
    }
}
