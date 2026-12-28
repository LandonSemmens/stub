import XCTest
@testable import StubCore

final class ReceiptTests: XCTestCase {
    private let today = Day(2026, 12, 28)
    /// Each line can be "left|right", like a real receipt read as two pieces.
    private func read(_ lines: [String], big: Int = 0) -> ReceiptFacts {
        var out: [ReadText] = []
        for (i, l) in lines.enumerated() {
            for (j, p) in l.split(separator: "|").enumerated() {
                out.append(ReadText(text: String(p), x: Double(j) * 0.7, y: Double(i) * 0.04 + Double(j) * 0.002, w: 0.2, h: i == big ? 0.03 : 0.02))
            }
        }
        return ReceiptReader.read(out.shuffled(), today: today)
    }

    func testDiner() {
        let f = read(["MAGNOLIA DINER", "12 Main Street", "Mobile, AL 36602", "12/28/2026 12:14 PM", "2 Lunch plate|27.90", "Subtotal|34.40",
                      "Tax|3.44", "Tip|6.96", "Total|$44.80", "Cash|50.00", "Change|5.20"])
        XCTAssertEqual(f, ReceiptFacts(merchant: "Magnolia Diner", totalCents: 4480, day: today, guess: .clientMeals))
    }

    func testStoreNumberAndThousands() {
        let f = read(["OFFICE DEPOT #2214", "Dec 3, 2026", "SUBTOTAL|1,100.00", "TOTAL TAX|134.50", "TOTAL|1,234.50"])
        XCTAssertEqual(f.merchant, "Office Depot"); XCTAssertEqual(f.totalCents, 123450)
        XCTAssertEqual(f.day, Day(2026, 12, 3)); XCTAssertEqual(f.guess, .supplies)
    }

    func testTotalOnTheNextRowAndMisreadPoint() {
        XCTAssertEqual(read(["Shop", "AMOUNT DUE", "18 .00"]).totalCents, 1800)
        XCTAssertEqual(read(["Shop", "Total|44,80"]).totalCents, 4480)
    }

    func testNoTotalWordTakesTheLargestThatIsNotCash() {
        XCTAssertEqual(read(["Shop", "Thing|12.00", "Other|9.50", "Cash|20.00"]).totalCents, 1200)
        XCTAssertNil(read(["Shop", "Nothing here"]).totalCents)
    }

    func testDates() {
        XCTAssertEqual(read(["Shop", "2026-11-02"]).day, Day(2026, 11, 2))
        XCTAssertEqual(read(["Shop", "05 Nov 26"]).day, Day(2026, 11, 5))
        XCTAssertEqual(read(["Shop", "1-5-26"]).day, Day(2026, 1, 5))
        XCTAssertNil(read(["Shop", "13/45/2026"]).day)
        XCTAssertNil(read(["Shop", "Expires 01/01/2030"]).day)
    }

    func testGuesses() {
        XCTAssertEqual(CategoryGuess.guess(merchant: "Shell", text: ""), .carCosts)
        XCTAssertNil(CategoryGuess.guess(merchant: "Shelley Smith", text: ""))
        XCTAssertEqual(CategoryGuess.guess(merchant: "Corner Mart", text: "REGULAR UNLEADED\n10.2 GALLONS"), .carCosts)
        XCTAssertEqual(CategoryGuess.guess(merchant: "Holiday Inn", text: ""), .travel)
        XCTAssertEqual(CategoryGuess.guess(merchant: "City Garage", text: ""), .parking)
        XCTAssertNil(CategoryGuess.guess(merchant: "Walmart", text: "MILK 3.00"))
    }

    func testLearnsFromTheLastCorrection() {
        var a = Entry(day: today, merchant: "Walmart", amountCents: 1, category: .supplies); a.updatedAt = Date(timeIntervalSince1970: 1)
        var b = Entry(day: today, merchant: "walmart", amountCents: 1, category: .gifts); b.updatedAt = Date(timeIntervalSince1970: 2)
        XCTAssertEqual(CategoryGuess.learned(merchant: "Walmart ", from: [b, a])?.category, .gifts)
    }
}
