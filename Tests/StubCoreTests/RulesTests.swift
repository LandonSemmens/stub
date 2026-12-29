import XCTest
@testable import StubCore

// Foundation also has a Category on macOS.
typealias Category = StubCore.Category

final class RulesTests: XCTestCase {
    private func entry(_ c: Category, _ cents: Int, _ day: Day = Day(2026, 12, 1), person: String = "", percent: Int? = nil) -> Entry {
        var e = Entry(day: day, merchant: "Store", amountCents: cents, category: c)
        e.person = person
        e.workPercent = percent
        return e
    }
    private func sum(_ e: [Entry], _ l: Library = Library()) -> YearSummary { YearSummary(year: 2026, entries: e, library: l) }

    func testMealsAreHalf() { XCTAssertEqual(sum([entry(.clientMeals, 4480)]).total, 2240) }

    func testGiftCapIsPerPersonPerYear() {
        let s = sum([entry(.gifts, 2000, Day(2026, 1, 5), person: "Ann"), entry(.gifts, 2000, Day(2026, 6, 5), person: " ann "),
                     entry(.gifts, 4000, person: "Bob"), entry(.gifts, 1000, Day(2025, 12, 31), person: "Bob")])
        XCTAssertEqual(s.total, 2500 + 2500)
        XCTAssertEqual(s.counts(s.entries[1]), 500)
    }

    func testWorkPercent() {
        XCTAssertEqual(sum([entry(.phoneInternet, 8500, percent: 70)]).total, 5950)
        XCTAssertEqual(sum([entry(.phoneInternet, 8500)]).total, 0, "No percent set, so nothing counts yet")
        XCTAssertEqual(sum([entry(.software, 2000)]).total, 2000)
        XCTAssertEqual(sum([entry(.supplies, 2000, percent: 10)]).total, 2000, "Supplies ignore a leftover percent")
    }

    func testThingsThatNeverCount() {
        let s = sum([entry(.carCosts, 4000), entry(.clothing, 9000), entry(.firstLicense, 20000), entry(.unsorted, 500), entry(.notBusiness, 1)])
        XCTAssertEqual(s.total, 0)
        XCTAssertEqual(s.firstLicenseCents, 20000)
        XCTAssertTrue(s.lines.isEmpty)
    }

    func testStartupCap() {
        XCTAssertEqual(sum([entry(.startup, 4_000_00), entry(.startup, 3_000_00)]).total, 5_000_00)
        XCTAssertEqual(sum([entry(.startup, 52_000_00)]).total, 3_000_00)
        XCTAssertEqual(sum([entry(.startup, 60_000_00)]).total, 0)
    }

    func testHomeOffice() {
        let r = TaxRules.forYear(2026)
        XCTAssertEqual(HomeOffice(feet: 300, months: 12).simpleCents(r), 1_500_00)
        XCTAssertEqual(HomeOffice(feet: 500, months: 12).simpleCents(r), 1_500_00)
        XCTAssertEqual(HomeOffice(feet: 120, months: 1).simpleCents(r), 50_00)
        XCTAssertEqual(HomeOffice(feet: 150, months: 12, homeFeet: 1500, monthlyCostCents: 1_500_00).bestCents(r), 1_800_00)
        var l = Library()
        l.homeOffice["2026"] = HomeOffice(feet: 100, months: 12)
        XCTAssertEqual(sum([], l).total, 500_00)
        XCTAssertEqual(sum([], l).lines.map(\.line), ["30"])
        l.payType = .employee
        XCTAssertEqual(sum([], l).total, 0)
    }

    func testDailyMealsRate() {
        let r = TaxRules.forYear(2026)
        XCTAssertEqual(r.dailyMeals(days: 3), 6800 + 2 * 5100)
        XCTAssertEqual(r.dailyMeals(days: 1), 5100)
        XCTAssertEqual(r.dailyMeals(days: 0), 0)
    }

    func testLinesAreInFormOrder() {
        let s = sum([entry(.education, 100), entry(.leads, 100), entry(.travel, 100), entry(.clientMeals, 100), entry(.interest, 100),
                     entry(.carLoanInterest, 100, percent: 100), entry(.parking, 100)])
        XCTAssertEqual(s.lines.map(\.line), ["8", "9", "16b", "16c", "24a", "24b", "27b"])
    }

    func testDeletedAndSavingsStayOut() {
        var gone = entry(.supplies, 1000); gone.deletedAt = .now
        var ira = entry(.personalSaving, 7000_00); ira.savingID = "ira"
        XCTAssertEqual(sum([gone, ira]).entries.count, 0)
    }

    func testMissing() {
        let r = TaxRules.forYear(2026)
        XCTAssertEqual(Missing.from(entry(.unsorted, 100), rules: r), .category)
        XCTAssertEqual(Missing.from(entry(.supplies, 0), rules: r), .amount)
        XCTAssertEqual(Missing.from(entry(.gifts, 100), rules: r), .person)
        XCTAssertEqual(Missing.from(entry(.clientMeals, 100, person: "Ann"), rules: r), .reason)
        XCTAssertNil(Missing.from(entry(.supplies, 7499), rules: r))
        XCTAssertEqual(Missing.from(entry(.supplies, 7500), rules: r), .receipt)
        var hotel = entry(.travel, 5000); hotel.merchant = "Hampton Inn"; hotel.note = "Mobile, training"
        XCTAssertEqual(Missing.from(hotel, rules: r), .hotelReceipt)
        hotel.receipt = "x.jpg"
        XCTAssertNil(Missing.from(hotel, rules: r))
    }

    func testBillsCatchUp() {
        var b = Bill(merchant: "Phone", amountCents: 8500, category: .phoneInternet, start: Day(2026, 1, 31), loggedThrough: Day(2026, 1, 31))
        XCTAssertEqual(b.due(through: Day(2026, 4, 1)), [Day(2026, 2, 28), Day(2026, 3, 31)])
        b.loggedThrough = Day(2026, 3, 31)
        XCTAssertEqual(b.due(through: Day(2026, 4, 30)), [Day(2026, 4, 30)])
        b.stopped = true
        XCTAssertEqual(b.due(through: Day(2027, 1, 1)), [])
        b.stopped = false; b.every = .year
        XCTAssertEqual(b.due(through: Day(2028, 1, 31)), [Day(2027, 1, 31), Day(2028, 1, 31)])
    }

    func testFinderDropsWhatIsClaimedOrHidden() {
        var l = Library()
        l.hidden["2026"] = ["cpa"]
        let ids = Finder.unclaimed(sum([entry(.eo, 100)]), library: l).map(\.id)
        XCTAssertFalse(ids.contains("eo")); XCTAssertFalse(ids.contains("cpa")); XCTAssertTrue(ids.contains("home"))
        XCTAssertEqual(Set(Finder.all.map(\.id)).count, Finder.all.count)
    }

    func testMergeKeepsNewer() throws {
        var a = entry(.supplies, 100); a.updatedAt = Date(timeIntervalSince1970: 10)
        var b = a; b.amountCents = 200; b.updatedAt = Date(timeIntervalSince1970: 20)
        XCTAssertEqual(Merge.entries([b], [a]).map(\.amountCents), [200])
        XCTAssertEqual(Merge.entries([a], [b]).map(\.amountCents), [200])
    }

    func testSavedEntriesReadBack() throws {
        var e = entry(.clientMeals, 4480, person: "Ann"); e.receipt = "2026/Receipts/x.jpg"
        let back = try JSON.decode(Entry.self, from: JSON.encode(e))
        XCTAssertEqual(back.amountCents, 4480); XCTAssertEqual(back.day, e.day); XCTAssertEqual(back.receipt, e.receipt)
        let future = #"{"id":"6F1C1B0E-5C1B-4F0B-9B0A-0C6A7C0D9E11","day":"2027-02-01","category":"spaceTravel","newThing":1}"#
        XCTAssertEqual(try JSON.decode(Entry.self, from: Data(future.utf8)).category, .unsorted)
        XCTAssertEqual(try JSON.decode(Library.self, from: Data("{}".utf8)), Library())
    }

    func testFileNames() {
        var e = entry(.supplies, 3116); e.merchant = "A/B: Store*"
        let first = FileNames.receipt(for: e, ext: "jpg", taken: [])
        XCTAssertEqual(first, "2026/Receipts/2026-12-01 A B Store 31.16.jpg")
        XCTAssertEqual(FileNames.receipt(for: e, ext: "jpg", taken: [first]), "2026/Receipts/2026-12-01 A B Store 31.16 2.jpg")
    }

    func testSpreadsheetCells() {
        XCTAssertEqual(Spreadsheet.cell("=1+1"), "'=1+1")
        XCTAssertEqual(Spreadsheet.cell("a,\"b\""), "\"a,\"\"b\"\"\"")
    }

    func testOnlyAnUntouchedLibraryIsReplacedOnRestore() {
        var l = Library()
        l.payType = .statutory
        XCTAssertTrue(l.isFresh)
        l.percents["phoneInternet"] = 70
        XCTAssertFalse(l.isFresh)
    }
}
