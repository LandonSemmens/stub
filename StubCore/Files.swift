import Foundation

enum FileNames {
    /// "2026/Receipts/2026-12-28 Office Depot 31.16.jpg", with " 2" added when that's taken.
    static func receipt(for e: Entry, ext: String, taken: Set<String>, page: Int = 1) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|#%").union(.controlCharacters).union(.newlines)
        var name = e.title.components(separatedBy: bad).joined(separator: " ")
            .replacing(pattern: #"\s{2,}"#, with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        name = String(name.prefix(50))
        let folder = e.savingID == nil ? "Receipts" : "Other documents"
        let base = "\(e.day.year)/\(folder)/\(e.day) \(name) \(Money.plain(e.paid))" + (page > 1 ? " page \(page)" : "")
        var path = "\(base).\(ext)"
        var n = 2
        while taken.contains(path) { path = "\(base) \(n).\(ext)"; n += 1 }
        return path
    }

    static func data(month: String) -> String { "\(month.prefix(4))/Data/\(month).json" }
    static func spreadsheet(year: Int) -> String { "\(year)/Write-offs \(year).csv" }
    static func summary(year: Int) -> String { "\(year)/Tax summary \(year).pdf" }
    static let settings = "settings.json"
}

enum Spreadsheet {
    static func csv(_ s: YearSummary) -> Data {
        var rows = [["Date", "Paid to", "Category", "Schedule C line", "Receipt total", "Work amount", "Work percent", "Counts",
                     "Who", "Why or where", "Held back from commission", "Receipt"]]
        for e in s.entries {
            let percent = e.category.percentMode == .none ? "" : e.workPercent.map { "\($0)%" } ?? ""
            rows.append([e.day.description, e.merchant, e.category.title, e.category.line, Money.plain(e.paid), Money.plain(e.amountCents), percent,
                         Money.plain(s.counts(e)), e.person, e.note, e.heldBack ? "Yes" : "",
                         e.files.map { ($0 as NSString).lastPathComponent }.joined(separator: "; ")])
        }
        if s.homeOfficeCents > 0 {
            rows.append(["\(s.year)", "Home office", "Home office", "30", "", "", "", Money.plain(s.homeOfficeCents), "", "", "", ""])
        }
        rows.append(["", "Total", "", "", "", "", "", Money.plain(s.total), "", "", "", ""])
        let text = rows.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
        return Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8) // The mark makes Excel read it as UTF-8.
    }

    static func cell(_ s: String) -> String {
        // A store name starting with "=" must not run as a formula.
        let safe = s.first.map { "=+-@\t\r".contains($0) } == true ? "'" + s : s
        guard safe.contains(where: { ",\"\n\r".contains($0) }) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
