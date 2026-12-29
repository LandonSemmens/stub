import Foundation

/// Reads a bank or card statement saved as CSV and finds purchases that aren't logged yet.
enum BankStatement {
    struct Line: Identifiable, Equatable {
        let id: String
        let day: Day
        let text: String
        let cents: Int
        let merchant: String
        var guess: Category?
    }

    struct Result: Equatable {
        /// Matches a work category.
        var work: [Line] = []
        /// Restaurants, which count only with a client or on a trip.
        var meals: [Line] = []
        var other: [Line] = []
        var alreadyLogged = 0
        var dates: ClosedRange<Day>?
    }

    enum Failure: LocalizedError {
        case notReadable
        var errorDescription: String? {
            "Stub couldn’t find dates and amounts in that file. On your bank’s website, choose CSV when you download the statement. PDF and Excel files won’t work."
        }
    }

    static func check(_ data: Data, entries: [Entry], library: Library) throws -> Result {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let lines = try purchases(rows(text))
        var r = Result()
        if let first = lines.map(\.day).min(), let last = lines.map(\.day).max() { r.dates = first...last }
        var unused = entries.filter { $0.deletedAt == nil && $0.paid > 0 }
        for var l in lines {
            // Cards post a few days late, so a match can be off by a little. The closest day wins.
            let near = unused.indices.filter { unused[$0].paid == l.cents && abs(unused[$0].day.days(to: l.day)) <= 5 }
                .min { abs(unused[$0].day.days(to: l.day)) < abs(unused[$1].day.days(to: l.day)) }
            if let near { unused.remove(at: near); r.alreadyLogged += 1; continue }
            if library.dismissed.contains(l.id) { continue }
            l.guess = learned(l, entries) ?? CategoryGuess.guess(merchant: l.text, text: "")
            switch l.guess {
            case .some(.clientMeals), .some(.travelMeals): r.meals.append(l)
            case .some(let c) where !c.isExcluded || c == .firstLicense: r.work.append(l)
            case .some(.carCosts), .some(.clothing), .some(.entertainment), .some(.notBusiness): continue
            default: r.other.append(l)
            }
        }
        return r
    }

    /// The newest logged store whose name is in the bank's text.
    private static func learned(_ l: Line, _ entries: [Entry]) -> Category? {
        let t = CategoryGuess.normal(l.text)
        return entries.filter { $0.deletedAt == nil && $0.savingID == nil && $0.category != .unsorted }
            .filter { let m = CategoryGuess.normal($0.merchant); return m.count >= 4 && t.hasWord(m) }
            .max { $0.updatedAt < $1.updatedAt }?.category
    }

    // MARK: Finding the columns

    static func purchases(_ rows: [[String]]) throws -> [Line] {
        guard let c = Columns(rows) else { throw Failure.notReadable }
        var found: [(day: Day, text: String, cents: Int, isOut: Bool?)] = []
        for r in rows.dropFirst(c.start) where r.count > c.date && r.count > c.text {
            guard let day = day(r[c.date]) else { continue }
            let text = r[c.text].replacing(pattern: #"\s{2,}"#, with: " ").trimmed
            if let o = c.out, r.count > o, let n = amount(r[o]), n != 0 {
                // A debit column of its own. Money coming in sits in the other column.
                found.append((day, text, abs(n), true))
            } else if let a = c.amount, r.count > a, let n = amount(r[a]), n != 0 {
                var isOut: Bool?
                if let k = c.kind, r.count > k {
                    let s = r[k].lowercased()
                    if s.contains("debit") || s.contains("sale") || s.contains("purchase") || s == "dr" { isOut = true }
                    if s.contains("credit") || s.contains("payment") || s.contains("return") || s == "cr" { isOut = false }
                }
                found.append((day, text, n, isOut))
            }
        }
        guard !found.isEmpty else { throw Failure.notReadable }
        // Banks disagree on whether a purchase is minus or plus. Most lines are purchases, so go with the majority.
        let minus = found.filter { $0.cents < 0 }.count
        let purchasesAreMinus = minus * 2 >= found.count
        let skip = ["payment thank you", "autopay", "transfer", "atm ", "deposit", "payroll", "interest charge", "online payment", "mobile payment"]
        var seen: [String: Int] = [:]
        return found.compactMap { f in
            guard f.isOut ?? ((f.cents < 0) == purchasesAreMinus) else { return nil }
            let low = f.text.lowercased() + " "
            guard !skip.contains(where: { low.contains($0) }) else { return nil }
            let key = "bank|\(f.day)|\(abs(f.cents))|\(low.trimmed)"
            seen[key, default: 0] += 1
            return Line(id: mark("\(key)|\(seen[key]!)"), day: f.day, text: f.text, cents: abs(f.cents), merchant: tidy(f.text))
        }
    }

    /// A short code for a line, so skipped lines can be remembered without keeping the bank's text.
    private static func mark(_ s: String) -> String {
        "bank|" + String(s.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 36)
    }

    private struct Columns {
        var start = 0, date = 0, text = 0
        var amount: Int?, out: Int?, kind: Int?

        init?(_ rows: [[String]]) {
            for (i, r) in rows.prefix(25).enumerated() {
                let h = r.map { $0.lowercased().trimmed }
                func first(_ names: [String]) -> Int? {
                    for n in names { if let i = h.firstIndex(of: n) { return i } }
                    for n in names { if let i = h.firstIndex(where: { $0.contains(n) }) { return i } }
                    return nil
                }
                guard let d = first(["transaction date", "trans. date", "date", "posting date", "posted date"]),
                      let t = first(["description", "merchant", "payee", "name", "details", "memo"]), t != d else { continue }
                let o = first(["debit", "withdrawal", "withdrawals", "money out"])
                let a = h.firstIndex(of: "amount") ?? h.firstIndex { $0.contains("amount") && !$0.contains("debit") && !$0.contains("credit") }
                guard o != nil || a != nil else { continue }
                (start, date, text, out) = (i + 1, d, t, o)
                amount = a == o ? nil : a
                kind = h.firstIndex { ["type", "transaction type", "details", "credit debit indicator", "credit/debit"].contains($0) }
                if kind == text { kind = nil }
                return
            }
            // No headings: find a date, an amount and the longest text by looking.
            let sample = rows.filter { $0.count >= 3 }.prefix(20)
            guard sample.count >= 1, let width = sample.map(\.count).min() else { return nil }
            func all(_ test: (String) -> Bool) -> Int? { (0..<width).first { c in sample.allSatisfy { test($0[c]) } } }
            guard let d = all({ BankStatement.day($0) != nil }),
                  let a = all({ BankStatement.day($0) == nil && $0.contains(".") && BankStatement.amount($0) != nil }) else { return nil }
            var letters = [Int](repeating: 0, count: width)
            for r in sample { for c in 0..<width { letters[c] += r[c].filter(\.isLetter).count } }
            guard let most = letters.max(), most > 0, let t = letters.firstIndex(of: most) else { return nil }
            (date, text, amount) = (d, t, a)
        }
    }

    // MARK: Cells

    static func amount(_ s: String) -> Int? {
        var t = s.trimmed.filter { !"$, \u{00A0}\"".contains($0) }
        guard !t.isEmpty else { return nil }
        var minus = false
        if t.hasPrefix("("), t.hasSuffix(")") { minus = true; t = String(t.dropFirst().dropLast()) }
        if t.hasPrefix("-") || t.hasPrefix("−") { minus = true; t.removeFirst() } else if t.hasPrefix("+") { t.removeFirst() }
        if t.hasSuffix("-") { minus = true; t.removeLast() }
        return Money.parse(t).map { minus ? -$0 : $0 }
    }

    static func day(_ s: String) -> Day? {
        let first = s.trimmed.split(whereSeparator: { $0 == " " || $0 == "T" }).first.map(String.init) ?? ""
        let p = first.split(whereSeparator: { "/-.".contains($0) }).compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        let (y, m, d) = p[0] > 31 ? (p[0], p[1], p[2]) : (p[2] < 100 ? 2000 + p[2] : p[2], p[0], p[1])
        return Day.isReal(y, m, d) ? Day(y, m, d) : nil
    }

    /// "SQ *MAGNOLIA DINER 0412 MOBILE AL" becomes "Magnolia Diner".
    static func tidy(_ s: String) -> String {
        var t = s.replacing(pattern: #"^(?:pos\s+)?(?:debit card|debit|purchase|checkcard|card purchase|recurring|pos)(?:\s+(?:purchase|authorized on))?\s+(?:\d{2}/?\d{2}\s+)?"#, with: "")
        t = t.replacing(pattern: #"^(?:sq|tst|sp|py|pp|paypal|in)\s?\*\s?"#, with: "")
        t = t.replacing(pattern: #"\s+(?:#|\d{3,}|\d{3}-\d{3}).*$"#, with: "")
        t = t.replacing(pattern: #"\*\S*$"#, with: "")
        t = t.replacing(pattern: #"\s+[A-Z]{2}$"#, with: "")
        let clean = ReceiptReader.tidy(t)
        return clean.isEmpty ? ReceiptReader.tidy(s) : clean
    }

    /// Splits CSV into cells, with quotes and either kind of line ending.
    static func rows(_ text: String) -> [[String]] {
        let body = (text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let head = body.prefix(2000)
        var comma: Character = ","
        for other: Character in [";", "\t"] where head.filter({ $0 == other }).count > head.filter({ $0 == comma }).count { comma = other }
        var out: [[String]] = [], row: [String] = [], cell = ""
        var quoted = false
        var i = body.startIndex
        while i < body.endIndex {
            let ch = body[i]
            let next = body.index(after: i)
            if quoted {
                if ch == "\"" {
                    if next < body.endIndex, body[next] == "\"" { cell.append("\""); i = body.index(after: next); continue }
                    quoted = false
                } else { cell.append(ch) }
            } else if ch == "\"", cell.trimmed.isEmpty { quoted = true; cell = "" }
            else if ch == comma { row.append(cell.trimmed); cell = "" }
            else if ch == "\n" {
                row.append(cell.trimmed); cell = ""
                if row.contains(where: { !$0.isEmpty }) { out.append(row) }
                row = []
            } else { cell.append(ch) }
            i = next
        }
        row.append(cell.trimmed)
        if row.contains(where: { !$0.isEmpty }) { out.append(row) }
        return out
    }
}
