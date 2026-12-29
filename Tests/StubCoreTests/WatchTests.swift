import XCTest
@testable import StubCore

final class WatchTests: XCTestCase {
    private func e(_ m: Int, _ d: Int, _ who: String, _ cents: Int, _ c: StubCore.Category = .supplies, at: Double = 0) -> Entry {
        var x = Entry(day: Day(2026, m, d), merchant: who, amountCents: cents, category: c)
        x.createdAt = Date(timeIntervalSince1970: at)
        return x
    }

    // MARK: Doubles

    func testSameReceiptTwice() {
        let a = e(12, 1, "Office Depot", 3116, at: 1), b = e(12, 3, "office depot", 3116, at: 2)
        XCTAssertEqual(Watch.doubles([b, a]).map(\.copy.id), [b.id])
        XCTAssertTrue(Watch.doubles([a, e(12, 5, "Office Depot", 3116, at: 2)]).isEmpty, "Four days apart")
        XCTAssertTrue(Watch.doubles([a, e(12, 1, "Staples", 3116, at: 2)]).isEmpty, "Different store")
        XCTAssertEqual(Watch.doubles([a, e(12, 1, "", 3116, at: 2)]).count, 1, "Typed with no store")
        var kept = b; kept.notDouble = true
        XCTAssertTrue(Watch.doubles([a, kept]).isEmpty)
        var part = b; part.paidCents = 5000
        XCTAssertTrue(Watch.doubles([a, part]).isEmpty, "Compares what was paid")
    }

    // MARK: Missing bills

    func testMissingBill() {
        let past = [e(9, 12, "Zoom", 1599, .software), e(10, 12, "Zoom", 1599, .software), e(11, 12, "Zoom", 1699, .software)]
        let today = Day(2026, 12, 20)
        XCTAssertEqual(Watch.missingBills(past, library: Library(), today: today).map(\.last.amountCents), [1699])
        XCTAssertTrue(Watch.missingBills(past, library: Library(), today: Day(2026, 12, 13)).isEmpty, "Too early")
        XCTAssertTrue(Watch.missingBills(past + [e(12, 2, "Zoom", 1599, .software)], library: Library(), today: today).isEmpty)
        XCTAssertTrue(Watch.missingBills(Array(past.dropFirst()), library: Library(), today: today).isEmpty, "Only two months")
        var l = Library(); l.dismissed = ["bill|2026-12|zoom"]
        XCTAssertTrue(Watch.missingBills(past, library: l, today: today).isEmpty)
        let uneven = [e(9, 1, "Leads", 5000, .leads), e(10, 1, "Leads", 20000, .leads), e(11, 1, "Leads", 9000, .leads)]
        XCTAssertTrue(Watch.missingBills(uneven, library: Library(), today: today).isEmpty)
    }

    func testMissingBillAcrossNewYear() {
        let past = [e(10, 5, "Zoom", 1599, .software), e(11, 5, "Zoom", 1599, .software), e(12, 5, "Zoom", 1599, .software)]
        XCTAssertEqual(Watch.missingBills(past, library: Library(), today: Day(2027, 1, 9)).count, 1)
    }

    // MARK: Tax guess

    func testTaxSaved() {
        XCTAssertEqual(TaxGuess.saved(965_15, pay: .contractor, rate: 12), 270_74)
        XCTAssertEqual(TaxGuess.saved(1000_00, pay: .statutory, rate: 0), 50_00)
        XCTAssertNil(TaxGuess.saved(1000_00, pay: .employee, rate: 12))
        XCTAssertEqual(TaxGuess.text(270_74), "$270"); XCTAssertEqual(TaxGuess.text(1234_00), "$1,230")
    }

    // MARK: Saved files

    func testNewFieldsSurviveAndOldFilesOpen() throws {
        var a = e(12, 1, "Walmart", 2000); a.paidCents = 5000; a.pages = ["2026/Receipts/x page 2.jpg"]; a.unsure = true
        XCTAssertEqual(try JSON.decode(Entry.self, from: JSON.encode(a)).paidCents, 5000)
        XCTAssertEqual(try JSON.decode(Entry.self, from: JSON.encode(a)).pages.count, 1)
        let old = Data(#"{"id":"6F1B7C3E-6C0B-4B7B-9A55-0C1A2B3C4D5E","day":"2026-12-01","amountCents":100}"#.utf8)
        XCTAssertFalse(try JSON.decode(Entry.self, from: old).unsure)
        XCTAssertEqual(try JSON.decode(Library.self, from: Data("{}".utf8)).taxRate, 12)
    }

    func testPagesAndPartReceiptsAreNamed() {
        var a = e(12, 1, "Walmart", 2000); a.paidCents = 5000
        XCTAssertEqual(FileNames.receipt(for: a, ext: "jpg", taken: [], page: 2), "2026/Receipts/2026-12-01 Walmart 50.00 page 2.jpg")
    }

    func testOnlyAPrintedTotalIsSure() {
        func read(_ t: String...) -> ReceiptFacts {
            ReceiptReader.read(t.enumerated().map { ReadText(text: $1, x: 0, y: Double($0) * 0.05, w: 0.3, h: 0.02) }, today: Day(2026, 12, 28))
        }
        XCTAssertTrue(read("Shop", "Total 12.00").sureTotal)
        XCTAssertFalse(read("Shop", "Thing 12.00").sureTotal)
        XCTAssertFalse(read("Shop").sureTotal)
    }
}

final class BankTests: XCTestCase {
    private func check(_ csv: String, _ entries: [Entry] = [], _ l: Library = Library()) throws -> BankStatement.Result {
        try BankStatement.check(Data(csv.utf8), entries: entries, library: l)
    }

    func testPurchasesAsMinus() throws {
        let r = try check("""
        Transaction Date,Post Date,Description,Category,Type,Amount,Memo
        12/20/2026,12/21/2026,OFFICE DEPOT #2214,Shopping,Sale,-31.16,
        12/19/2026,12/20/2026,SQ *MAGNOLIA DINER,Food & Drink,Sale,-44.80,
        12/18/2026,12/19/2026,WALMART SUPERCENTER,Groceries,Sale,"-1,208.10",
        12/17/2026,12/18/2026,SHELL OIL 5744,Gas,Sale,-40.00,
        12/15/2026,12/15/2026,Payment Thank You-Mobile,,Payment,500.00,
        12/14/2026,12/15/2026,OFFICE DEPOT #2214,Shopping,Return,12.00,
        """)
        XCTAssertEqual(r.work.map(\.merchant), ["Office Depot"]); XCTAssertEqual(r.work[0].guess, .supplies)
        XCTAssertEqual(r.meals.map(\.merchant), ["Magnolia Diner"])
        XCTAssertEqual(r.other.map(\.cents), [120810])
        XCTAssertEqual(r.dates, Day(2026, 12, 17)...Day(2026, 12, 20))
    }

    func testPurchasesAsPlus() throws {
        let r = try check("Date,Description,Amount\n12/20/2026,ZOOM.US 888-799-9666,15.99\n12/19/2026,VISTAPRINT,74.50\n12/18/2026,AUTOPAY PAYMENT,-300.00\n")
        XCTAssertEqual(r.work.map(\.cents), [1599, 7450]); XCTAssertEqual(r.work[1].guess, .leads)
    }

    func testDebitAndCreditColumns() throws {
        let r = try check("\u{FEFF}Account summary\r\n\r\nDate;Description;Debit;Credit;Balance\r\n2026-12-20;POS DEBIT 1220 STAPLES 0114 MOBILE AL;22.00;;100.00\r\n2026-12-19;PAYROLL;;900.00;122.00\r\n")
        XCTAssertEqual(r.work.map(\.merchant), ["Staples"]); XCTAssertEqual(r.work.map(\.cents), [2200])
    }

    func testNoHeadings() throws {
        let r = try check("\"12/20/2026\",\"-31.16\",\"*\",\"\",\"OFFICE DEPOT 2214 MOBILE AL\"\n\"12/21/2026\",\"-8.00\",\"*\",\"\",\"CITY PARKING\"\n")
        XCTAssertEqual(r.work.map(\.guess), [.supplies, .parking])
    }

    func testLeavesOutLoggedAndDismissed() throws {
        let csv = "Date,Description,Amount\n12/22/2026,STAPLES,-20.00\n12/22/2026,STAPLES,-20.00\n12/21/2026,ZOOM.US,-15.99\n"
        var part = Entry(day: Day(2026, 12, 20), merchant: "Staples", amountCents: 500, category: .supplies); part.paidCents = 2000
        let r = try check(csv, [part])
        XCTAssertEqual(r.alreadyLogged, 1, "One entry covers one line")
        XCTAssertEqual(r.work.count, 2)
        var l = Library(); l.dismissed = [r.work[1].id]
        XCTAssertEqual(try check(csv, [part], l).work.count, 1)
    }

    func testLearnsStores() throws {
        let past = Entry(day: Day(2026, 1, 1), merchant: "Bluebird Gifts", amountCents: 1, category: .gifts)
        XCTAssertEqual(try check("Date,Description,Amount\n12/22/2026,BLUEBIRD GIFTS LLC MOBILE AL,-32.00\n", [past]).work.first?.guess, .gifts)
    }

    func testOtherFilesSayWhy() {
        XCTAssertThrowsError(try check("%PDF-1.7 nonsense"))
        XCTAssertThrowsError(try check(""))
        XCTAssertThrowsError(try check("Name,Phone\nA,1\n"))
    }

    func testCells() {
        XCTAssertEqual(BankStatement.amount("($1,234.50)"), -123450); XCTAssertEqual(BankStatement.amount("12.00-"), -1200)
        XCTAssertNil(BankStatement.amount("abc")); XCTAssertEqual(BankStatement.day("2026-12-20 00:00"), Day(2026, 12, 20))
        XCTAssertEqual(BankStatement.tidy("TST* HARBOR GRILL 0412 MOBILE AL"), "Harbor Grill")
    }
}
