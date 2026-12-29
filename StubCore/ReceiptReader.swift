import Foundation

/// One piece of text found on a receipt. Positions run 0 to 1 from the top left.
struct ReadText {
    var text: String
    var x: Double, y: Double, w: Double, h: Double
    var midY: Double { y + h / 2 }
}

struct ReceiptFacts: Equatable {
    var merchant = ""
    var totalCents: Int?
    /// False when no line said "total", so the amount is a guess or missing.
    var sureTotal = true
    var day: Day?
    var guess: Category?
}

enum ReceiptReader {
    struct Row { var text: String; var height: Double; var y: Double }

    static func read(_ pieces: [ReadText], today: Day = .today) -> ReceiptFacts {
        let rows = rows(pieces)
        var f = ReceiptFacts()
        f.merchant = merchant(rows)
        (f.totalCents, f.sureTotal) = total(rows)
        f.day = day(rows, today: today)
        f.guess = CategoryGuess.guess(merchant: f.merchant, text: rows.map(\.text).joined(separator: "\n"))
        return f
    }

    /// Puts "Total" and "44.80" back on one line when they were read as two pieces.
    static func rows(_ pieces: [ReadText]) -> [Row] {
        var groups: [[ReadText]] = []
        for p in pieces.sorted(by: { $0.midY < $1.midY }) {
            if let last = groups.last, let ref = last.last, abs(ref.midY - p.midY) < 0.5 * min(ref.h, p.h) {
                groups[groups.count - 1].append(p)
            } else {
                groups.append([p])
            }
        }
        return groups.map { g in
            let sorted = g.sorted { $0.x < $1.x }
            return Row(text: sorted.map(\.text).joined(separator: "  "), height: g.map(\.h).max() ?? 0, y: g[0].y)
        }
    }

    // MARK: Total

    static func amounts(_ text: String) -> [Int] {
        // "44 .80" and "44,80" are common misreads of 44.80.
        let fixed = text.replacing(pattern: #"(\d)\s?[.,]\s?(\d{2})(?!\d)"#, with: "$1.$2")
        return fixed.matches(#"(?<![\d.])\d{1,3}(?:,\d{3})+\.\d{2}(?!\d)|(?<![\d.,])\d{1,6}\.\d{2}(?!\d)"#)
            .compactMap { Money.parse($0[0]) }
    }

    static func total(_ rows: [Row]) -> (cents: Int?, sure: Bool) {
        let strong = ["grand total", "total due", "amount due", "balance due", "total paid", "amount paid",
                      "order total", "total charge", "total amount", "invoice total"]
        let notTotal = ["sub", "tax", "saving", "saved", "item", "discount", "point", "qty", "before", "tip"]
        let never = ["cash", "change", "tend", "saving", "saved", "discount", "balance forward", "gift card"]

        func best(_ wanted: (String) -> Bool) -> Int? {
            var found: [Int] = []
            for (i, r) in rows.enumerated() where wanted(r.text.lowercased()) {
                var a = amounts(r.text)
                if a.isEmpty, i + 1 < rows.count { a = amounts(rows[i + 1].text) }
                if let m = a.max() { found.append(m) }
            }
            return found.filter { $0 > 0 }.max()
        }

        if let t = best({ s in strong.contains { s.contains($0) } }) { return (t, true) }
        if let t = best({ s in s.contains("total") && !notTotal.contains { s.contains($0) } }) { return (t, true) }
        let largest = rows.filter { r in !never.contains { r.text.lowercased().contains($0) } }
            .flatMap { amounts($0.text) }.filter { $0 > 0 }.max()
        return (largest, false)
    }

    // MARK: Date

    static func day(_ rows: [Row], today: Day) -> Day? {
        let text = rows.map(\.text).joined(separator: "\n").lowercased()
        var found: [(at: Int, day: Day)] = []
        func add(_ y: Int, _ m: Int, _ d: Int, _ at: Int) {
            let year = y < 100 ? 2000 + y : y
            guard Day.isReal(year, m, d) else { return }
            let day = Day(year, m, d)
            // A little into tomorrow is fine (time zones). Old dates are usually something else.
            guard day <= Day(today.date.addingTimeInterval(86_400)), day.year >= today.year - 3 else { return }
            found.append((at, day))
        }
        for m in text.matchesWithPosition(#"(?<!\d)(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4}|\d{2})(?!\d)"#) {
            add(Int(m.groups[3]) ?? 0, Int(m.groups[1]) ?? 0, Int(m.groups[2]) ?? 0, m.at)
        }
        for m in text.matchesWithPosition(#"(?<!\d)(20\d{2})[/\-.](\d{1,2})[/\-.](\d{1,2})(?!\d)"#) {
            add(Int(m.groups[1]) ?? 0, Int(m.groups[2]) ?? 0, Int(m.groups[3]) ?? 0, m.at)
        }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let name = #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"#
        for m in text.matchesWithPosition(name + #"\s{0,2}(\d{1,2})(?:st|nd|rd|th)?,?\s{0,2}'?(\d{4}|\d{2})(?!\d|:)"#) {
            add(Int(m.groups[3]) ?? 0, (months.firstIndex(of: m.groups[1]) ?? 0) + 1, Int(m.groups[2]) ?? 0, m.at)
        }
        for m in text.matchesWithPosition(#"(?<!\d)(\d{1,2})[\s\-]"# + name + #"[\s\-,]{1,2}(\d{4}|\d{2})(?!\d|:)"#) {
            add(Int(m.groups[3]) ?? 0, (months.firstIndex(of: m.groups[2]) ?? 0) + 1, Int(m.groups[1]) ?? 0, m.at)
        }
        return found.min { $0.at < $1.at }?.day
    }

    // MARK: Store name

    static func merchant(_ rows: [Row]) -> String {
        let skip = ["receipt", "invoice", "welcome", "thank", "order", "www.", "http", "@", "cashier", "server",
                    "date", "tel", "phone", "total", "table", "customer copy", "merchant copy", "approved", "visa"]
        var best: (score: Double, text: String)?
        var place = 0
        for r in rows.prefix(12) {
            let t = r.text.trimmed
            let letters = t.filter(\.isLetter).count
            let digits = t.filter(\.isNumber).count
            let low = t.lowercased()
            guard letters >= 2, digits <= letters, !(t.first?.isNumber ?? true) || letters > digits * 2,
                  !skip.contains(where: { low.contains($0) }), amounts(t).isEmpty,
                  low.matches(#"^\d+\s+\w+.*\b(st|street|ave|avenue|rd|road|blvd|hwy|highway|dr|drive|ln|pkwy|suite)\b"#).isEmpty,
                  low.matches(#",\s*[a-z]{2}\s+\d{5}"#).isEmpty else { continue }
            let score = r.height * (1 - 0.12 * Double(place))
            if best == nil || score > best!.score { best = (score, t) }
            place += 1
            if place == 6 { break }
        }
        return tidy(best?.text ?? "")
    }

    static func tidy(_ name: String) -> String {
        var t = name.replacing(pattern: #"\s*(#|no\.?\s|store\s)\s*\d+.*$"#, with: "")
        t = t.replacing(pattern: #"\s{2,}"#, with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " *-_.:|~"))
        if t == t.uppercased() {
            t = t.split(separator: " ").map { w -> String in
                if ["USPS", "UPS", "CVS", "IRS", "NAIFA", "IHOP", "ATT"].contains(w) { return String(w) }
                let vowels = w.contains { "AEIOUY".contains($0) }
                return w.count <= 3 && (!vowels || w.contains("&")) ? String(w) : w.prefix(1) + w.dropFirst().lowercased()
            }.joined(separator: " ")
        }
        return String(t.prefix(40)).trimmed
    }
}

// MARK: - Small regular expression helpers

extension String {
    func replacing(pattern: String, with template: String) -> String {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return self }
        return r.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: template)
    }

    func matches(_ pattern: String) -> [[String]] { matchesWithPosition(pattern).map(\.groups) }

    func matchesWithPosition(_ pattern: String) -> [(at: Int, groups: [String])] {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return r.matches(in: self, range: NSRange(startIndex..., in: self)).map { m in
            (m.range.location, (0..<m.numberOfRanges).map { i in
                Range(m.range(at: i), in: self).map { String(self[$0]) } ?? ""
            })
        }
    }

    /// Whole words only, so "shell" doesn't match "shelley".
    func hasWord(_ word: String) -> Bool {
        !matches(#"(?<![a-z0-9])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![a-z0-9])"#).isEmpty
    }
}
