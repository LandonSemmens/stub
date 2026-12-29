import Foundation

/// A calendar day with no time and no time zone, so a receipt never slips to the day before.
struct Day: Hashable, Comparable, Codable, CustomStringConvertible {
    let year: Int, month: Int, day: Int

    init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = min(max(month, 1), 12)
        self.day = min(max(day, 1), Day.length(of: self.month, year: year))
    }

    init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    /// "2026-12-28"
    init?(_ text: String) {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, Day.isReal(p[0], p[1], p[2]) else { return nil }
        self.init(p[0], p[1], p[2])
    }

    static var today: Day { pretend ?? Day(.now) }
    /// Sample data and tests set this so "today" stays put.
    nonisolated(unsafe) static var pretend: Day?

    func adding(days n: Int) -> Day { Day(date.addingTimeInterval(Double(n) * 86_400)) }
    /// Whole days from this day to a later one.
    func days(to other: Day) -> Int { Int((other.date.timeIntervalSince(date) / 86_400).rounded()) }

    static func length(of month: Int, year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    static func isReal(_ y: Int, _ m: Int, _ d: Int) -> Bool {
        (1990...2100).contains(y) && (1...12).contains(m) && d >= 1 && d <= length(of: m, year: y)
    }

    var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var monthKey: String { String(format: "%04d-%02d", year, month) }

    /// Noon, so showing it in any time zone nearby keeps the same day.
    var date: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now
    }

    /// The same day some months on, held to the end of shorter months.
    func adding(months: Int) -> Day {
        let n = year * 12 + (month - 1) + months
        return Day(n / 12, n % 12 + 1, day)
    }

    static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let d = Day(s) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad day \(s)") }
        self = d
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}
