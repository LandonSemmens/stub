import Foundation

/// A bill that logs itself.
struct Bill: Identifiable, Codable, Equatable {
    enum Every: String, Codable, CaseIterable { case month, year }

    var id = UUID()
    var merchant: String
    var amountCents: Int
    var category: Category
    var workPercent: Int?
    var note = ""
    var every: Every = .month
    var start: Day
    var loggedThrough: Day
    var stopped = false

    /// Days that have come due since the last one logged.
    func due(through today: Day) -> [Day] {
        guard !stopped else { return [] }
        let step = every == .month ? 1 : 12
        var out: [Day] = []
        var n = step
        while n <= 1200 {
            let d = start.adding(months: n)
            if d > today { break }
            if d > loggedThrough { out.append(d) }
            n += step
        }
        return out
    }

    func entry(on day: Day) -> Entry {
        var e = Entry(day: day, merchant: merchant, amountCents: amountCents, category: category)
        e.workPercent = workPercent
        e.note = note
        e.billID = id
        return e
    }
}

struct HomeOffice: Codable, Equatable {
    var feet = 0
    var months = 12
    /// For the second way: the whole home, and what it costs a month.
    var homeFeet = 0
    var monthlyCostCents = 0

    func simpleCents(_ r: TaxRules) -> Int {
        max(0, min(feet, r.homeOfficeMaxFeet)) * r.homeOfficeCentsPerFoot * clampedMonths / 12
    }

    func actualCents() -> Int {
        guard homeFeet > 0, feet > 0 else { return 0 }
        return monthlyCostCents * clampedMonths * min(feet, homeFeet) / homeFeet
    }

    func bestCents(_ r: TaxRules) -> Int { max(simpleCents(r), actualCents()) }
    private var clampedMonths: Int { min(max(months, 0), 12) }
}

/// Everything that isn't an entry: how you're paid, percents, bills, home office, what you hid.
struct Library: Codable, Equatable {
    var payType: PayType = .contractor
    var percents: [String: Int] = [:]
    var bills: [Bill] = []
    var homeOffice: [String: HomeOffice] = [:]
    var hidden: [String: [String]] = [:]
    /// Federal tax rate, used only for the rough "tax saved" guess.
    var taxRate = 12
    var warnsMissingBills = true
    var warnsDoubles = true
    var showsYearEnd = true
    /// Year-end steps ticked off, by year.
    var yearEndDone: [String: [String]] = [:]
    /// Missing-bill notices and bank statement lines someone waved off.
    var dismissed: Set<String> = []
    var updatedAt = Date.distantPast

    init() {}

    /// Nothing here but the answer from setup, so a restored copy should win.
    var isFresh: Bool { percents.isEmpty && bills.isEmpty && homeOffice.isEmpty && hidden.isEmpty }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        payType = try c.decodeIfPresent(PayType.self, forKey: .payType) ?? .contractor
        percents = try c.decodeIfPresent([String: Int].self, forKey: .percents) ?? [:]
        bills = try c.decodeIfPresent([Bill].self, forKey: .bills) ?? []
        homeOffice = try c.decodeIfPresent([String: HomeOffice].self, forKey: .homeOffice) ?? [:]
        hidden = try c.decodeIfPresent([String: [String]].self, forKey: .hidden) ?? [:]
        taxRate = try c.decodeIfPresent(Int.self, forKey: .taxRate) ?? 12
        warnsMissingBills = try c.decodeIfPresent(Bool.self, forKey: .warnsMissingBills) ?? true
        warnsDoubles = try c.decodeIfPresent(Bool.self, forKey: .warnsDoubles) ?? true
        showsYearEnd = try c.decodeIfPresent(Bool.self, forKey: .showsYearEnd) ?? true
        yearEndDone = try c.decodeIfPresent([String: [String]].self, forKey: .yearEndDone) ?? [:]
        dismissed = try c.decodeIfPresent(Set<String>.self, forKey: .dismissed) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
    }
}

enum Merge {
    /// Joins what's on the phone with what's in the folder. The newer copy of an entry wins.
    static func entries(_ a: [Entry], _ b: [Entry]) -> [Entry] {
        var byID: [UUID: Entry] = [:]
        for e in a + b {
            if let old = byID[e.id], old.updatedAt >= e.updatedAt { continue }
            byID[e.id] = e
        }
        return byID.values.sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
    }
}

enum JSON {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .millisecondsSince1970
        return try e.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return try d.decode(type, from: data)
    }
}
