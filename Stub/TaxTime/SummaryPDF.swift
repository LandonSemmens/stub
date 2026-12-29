import UIKit

/// The preparer's summary on US Letter: totals by line, what was left out, then every entry.
enum SummaryPDF {
    private struct Column { let title: String; let width: CGFloat; var right = false }

    private static let margin: CGFloat = 40, width: CGFloat = 532, bottom: CGFloat = 742
    private static let body = UIFont.systemFont(ofSize: 9), bold = UIFont.boldSystemFont(ofSize: 9)
    private static let grey = UIColor(white: 0.4, alpha: 1)

    static func render(_ s: YearSummary, pay: PayType, savings: [(String, Int)]) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        return renderer.pdfData { ctx in
            var y: CGFloat = 0
            var page = 0

            func newPage() {
                ctx.beginPage()
                page += 1
                y = margin
                put("\(s.year) work write-offs, page \(page)", x: margin, y: 760, w: width, font: body, color: grey)
            }
            func table(_ columns: [Column], _ rows: [[String]], totals: [String]? = nil) {
                func line(_ cells: [String], font: UIFont, color: UIColor = .black) {
                    let heights = zip(cells, columns).map { c, col in measure(c, w: col.width - 6, font: font) }
                    let h = (heights.max() ?? 12) + 6
                    if y + h > bottom { newPage(); if font != bold { header() } }
                    var x = margin
                    for (c, col) in zip(cells, columns) {
                        put(c, x: x + 3, y: y + 3, w: col.width - 6, h: h, font: font, color: color, right: col.right)
                        x += col.width
                    }
                    y += h
                    rule(ctx, y)
                }
                func header() { line(columns.map(\.title), font: bold, color: grey) }
                if y + 40 > bottom { newPage() }
                header()
                for r in rows { line(r, font: body) }
                if let totals { line(totals, font: bold) }
                y += 16
            }
            func heading(_ t: String) {
                if y + 60 > bottom { newPage() }
                put(t, x: margin, y: y, w: width, font: .boldSystemFont(ofSize: 12))
                y += 20
            }
            func note(_ t: String) {
                let h = measure(t, w: width, font: body)
                if y + h > bottom { newPage() }
                put(t, x: margin, y: y, w: width, h: h, font: body, color: grey)
                y += h + 10
            }

            newPage()
            put("Work write-offs for \(s.year)", x: margin, y: y, w: width, font: .boldSystemFont(ofSize: 20))
            y += 30
            note("Life insurance sales. Paid as: \(pay.title). Mileage is kept in a separate log and isn’t included here.")

            let two = [Column(title: pay.usesScheduleC ? "Schedule C line" : "Type", width: 412), Column(title: "Counts", width: 120, right: true)]
            table(two, s.lines.map { [pay.usesScheduleC ? "\($0.line)  \($0.title)" : $0.title, Money.text($0.counts)] },
                  totals: ["Total", Money.text(s.total)])

            let other = s.categories.filter { $0.category.line == "27b" }
            if !other.isEmpty, pay.usesScheduleC {
                heading("Other expenses, line 27b")
                table([Column(title: "Kind", width: 412), Column(title: "Counts", width: 120, right: true)], other.map { [$0.category.title, Money.text($0.counts)] })
            }
            var asks: [[String]] = []
            if s.firstLicenseCents > 0 { asks.append(["First license costs. Left out of the total because the rules are disputed.", Money.text(s.firstLicenseCents)]) }
            for e in s.entries where !e.category.isExcluded && e.amountCents > s.rules.instantItemCents && [.equipment, .ownedGear].contains(e.category) {
                asks.append(["\(e.title): over \(Money.text(s.rules.instantItemCents)). Confirm how to write it off.", Money.text(e.amountCents)])
            }
            let held = s.entries.filter(\.heldBack).reduce(0) { $0 + $1.amountCents }
            if held > 0 { asks.append(["Held back from commissions. Counts only if the 1099 or W-2 shows pay before these came out.", Money.text(held)]) }
            if s.homeOfficeCents > 0 { asks.append(["Home office. Can’t be more than profit from this work.", Money.text(s.homeOfficeCents)]) }
            let startup = s.total(for: .startup).spent
            if startup > s.total(for: .startup).counts { asks.append(["Start-up costs above this year’s limit, to spread over 15 years.", Money.text(startup - s.total(for: .startup).counts)]) }
            if !asks.isEmpty {
                heading("Please check")
                table([Column(title: "Item", width: 412), Column(title: "Amount", width: 120, right: true)], asks)
            }
            if !savings.isEmpty {
                heading("For the personal return")
                table([Column(title: "Item", width: 412), Column(title: "Paid", width: 120, right: true)], savings.map { [$0.0, Money.text($0.1)] })
            }
            heading("Alabama")
            for t in TaxNotes.alabama(pay) { note(t) }

            newPage()
            heading("Every entry")
            table([Column(title: "Date", width: 58), Column(title: "Paid to", width: 104), Column(title: "Category", width: 92),
                   Column(title: "Who, why or where", width: 124), Column(title: "Receipt", width: 42),
                   Column(title: "Paid", width: 56, right: true), Column(title: "Counts", width: 56, right: true)],
                  s.entries.map { e in
                      [e.day.description, e.merchant, e.category.title + (e.category.percentMode != .none ? e.workPercent.map { ", \($0)% work" } ?? "" : ""),
                       [e.person, e.note].filter { !$0.isEmpty }.joined(separator: ". "), e.receipt == nil ? "" : "Yes",
                       Money.text(e.amountCents), Money.text(s.counts(e))]
                  })
        }
    }

    private static func attributed(_ s: String, _ font: UIFont, _ color: UIColor, _ right: Bool) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = right ? .right : .left
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }

    private static func measure(_ s: String, w: CGFloat, font: UIFont) -> CGFloat {
        let r = attributed(s.isEmpty ? " " : s, font, .black, false)
            .boundingRect(with: CGSize(width: w, height: 400), options: .usesLineFragmentOrigin, context: nil)
        return min(ceil(r.height), 60)
    }

    private static func put(_ s: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat = 40, font: UIFont, color: UIColor = .black, right: Bool = false) {
        attributed(s, font, color, right).draw(with: CGRect(x: x, y: y, width: w, height: h),
                                               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    private static func rule(_ ctx: UIGraphicsPDFRendererContext, _ y: CGFloat) {
        UIColor(white: 0.85, alpha: 1).setFill()
        ctx.fill(CGRect(x: margin, y: y, width: width, height: 0.5))
    }
}
