import Foundation

/// Money is whole cents everywhere, so totals always add up.
enum Money {
    /// "$1,234.50"
    static func text(_ cents: Int) -> String {
        let a = abs(cents)
        var whole = String(a / 100)
        var i = whole.count - 3
        while i > 0 { whole.insert(",", at: whole.index(whole.startIndex, offsetBy: i)); i -= 3 }
        return (cents < 0 ? "-$" : "$") + whole + "." + String(format: "%02d", a % 100)
    }

    /// "1234.50", for file names and spreadsheets.
    static func plain(_ cents: Int) -> String {
        (cents < 0 ? "-" : "") + String(abs(cents) / 100) + "." + String(format: "%02d", abs(cents) % 100)
    }

    /// Reads "$1,234.50", "44.8" or "18". Returns nil when it isn't an amount.
    static func parse(_ text: String) -> Int? {
        let t = text.filter { !"$, ".contains($0) }
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else { return nil }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts[0].count <= 7 else { return nil }
        let whole = Int(parts[0].isEmpty ? "0" : String(parts[0])) ?? 0
        guard parts.count == 2 else { return whole * 100 }
        guard parts[1].count <= 2 else { return nil }
        let frac = Int(String(parts[1]).padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        return whole * 100 + frac
    }

    /// `percent` of an amount, rounded to the nearest cent.
    static func share(_ cents: Int, percent: Int) -> Int { (cents * percent + 50) / 100 }
}
