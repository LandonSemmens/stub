import Foundation

/// Things worth a second look: the same receipt twice, and a usual bill that hasn't shown up.
enum Watch {
    /// The later copy of each pair, with the one it repeats.
    static func doubles(_ entries: [Entry]) -> [(copy: Entry, first: Entry)] {
        let live = entries.filter { $0.deletedAt == nil && $0.savingID == nil && $0.billID == nil && $0.paid > 0 }
            .sorted { $0.createdAt < $1.createdAt }
        var byAmount: [Int: [Entry]] = [:]
        var out: [(copy: Entry, first: Entry)] = []
        for e in live {
            if !e.notDouble, let first = byAmount[e.paid]?.first(where: { same($0, e) }) { out.append((e, first)) }
            byAmount[e.paid, default: []].append(e)
        }
        return out
    }

    private static func same(_ a: Entry, _ b: Entry) -> Bool {
        guard abs(a.day.days(to: b.day)) <= 3 else { return false }
        let x = CategoryGuess.normal(a.merchant), y = CategoryGuess.normal(b.merchant)
        return x == y ? (!x.isEmpty || a.category == b.category) : (x.isEmpty || y.isEmpty) && a.category == b.category
    }

    struct MissingBill: Identifiable, Equatable {
        let id: String
        let last: Entry
    }

    private static let billLike: Set<Category> = [.phoneInternet, .software, .eo, .dues, .officeRent, .leads, .bankFees]

    /// Stores paid in each of the last three months, about the same amount, with nothing yet this month.
    static func missingBills(_ entries: [Entry], library: Library, today: Day = .today) -> [MissingBill] {
        let months = (1...3).map { today.adding(months: -$0).monthKey }
        let live = entries.filter { $0.deletedAt == nil && $0.savingID == nil && !$0.merchant.trimmed.isEmpty && billLike.contains($0.category) }
        return Dictionary(grouping: live) { CategoryGuess.normal($0.merchant) }.compactMap { name, all -> MissingBill? in
            let id = "bill|\(today.monthKey)|\(name)"
            guard !library.dismissed.contains(id), !all.contains(where: { $0.day.monthKey == today.monthKey }) else { return nil }
            let recent = months.map { m in all.filter { $0.day.monthKey == m } }
            // Twice in one month isn't a monthly bill.
            guard recent.allSatisfy({ $0.count == 1 }) else { return nil }
            let each = recent.map { $0[0] }
            guard !each.contains(where: { e in library.bills.contains { $0.id == e.billID && !$0.stopped } }),
                  let low = each.map(\.paid).min(), let high = each.map(\.paid).max(), low > 0, high * 4 <= low * 5,
                  let latest = each.map(\.day.day).max(), today.day >= min(latest + 3, 28) else { return nil }
            return MissingBill(id: id, last: each[0])
        }
        .sorted { $0.id < $1.id }
    }
}

/// A rough guess at the tax a write-off total takes away.
enum TaxGuess {
    /// Federal rates people pick from.
    static let rates = [0, 10, 12, 22, 24, 32, 35, 37]

    /// Nil for a regular W-2, where it depends on the whole Alabama return.
    static func saved(_ writeOffs: Int, pay: PayType, rate: Int) -> Int? {
        guard pay.usesScheduleC, writeOffs > 0 else { return nil }
        // Contractors also skip 15.3% self-employment tax on 92.35% of it, and lose the deduction for half of that.
        let selfEmployment = pay == .contractor ? 0.9235 * 0.153 : 0
        // The 20% business income deduction means only 80% of profit was taxed federally.
        let federal = Double(rate) / 100 * (1 - selfEmployment / 2) * 0.8
        let alabama = 0.05
        return Int((Double(writeOffs) * (selfEmployment + federal + alabama)).rounded())
    }

    /// "$270", rounded so it doesn't look exact.
    static func text(_ cents: Int) -> String {
        let dollars = Double(cents) / 100
        let step = dollars < 100 ? 5.0 : dollars < 10_000 ? 10 : 100
        return Money.text(Int((dollars / step).rounded() * step) * 100).replacingOccurrences(of: ".00", with: "")
    }
}

struct YearEndStep: Identifiable {
    let id: String
    let title: String
    let detail: String

    static let all = [
        YearEndStep(id: "old", title: "Photograph older receipts", detail: "From earlier this year"),
        YearEndStep(id: "commission", title: "Find your commission statements", detail: "Look for fees taken out of your pay"),
        YearEndStep(id: "home", title: "Measure your home office", detail: "And take a photo of it"),
        YearEndStep(id: "bills", title: "Pay bills already due", detail: "Renewals, E&O, software, leads"),
        YearEndStep(id: "gear", title: "Buy gear you need anyway", detail: "It has to be in use by December 31"),
    ]

    static func left(_ library: Library, year: Int) -> Int {
        let done = Set(library.yearEndDone[String(year)] ?? [])
        return all.filter { !done.contains($0.id) }.count
    }
}
