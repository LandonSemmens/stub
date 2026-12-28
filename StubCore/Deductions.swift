import Foundation

/// Works out how much of each entry counts, and the totals for a year.
struct YearSummary {
    struct CategoryTotal: Identifiable {
        let category: Category
        var spent = 0
        var counts = 0
        var entries = 0
        var id: Category { category }
    }

    struct LineTotal: Identifiable {
        let line: String
        var counts: Int
        var id: String { line }
        var title: String { Category.lineTitle(line) }
    }

    let year: Int
    let rules: TaxRules
    let entries: [Entry]
    let categories: [CategoryTotal]
    let homeOfficeCents: Int
    /// First license costs: kept, shown, never added in.
    let firstLicenseCents: Int
    private let share: [UUID: Int]

    init(year: Int, entries all: [Entry], library: Library) {
        self.year = year
        let rules = TaxRules.forYear(year)
        self.rules = rules
        let live = all.filter { $0.day.year == year && $0.deletedAt == nil && $0.savingID == nil }
            .sorted { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }
        entries = live

        var share: [UUID: Int] = [:]
        var giftLeft: [String: Int] = [:]
        let startupTotal = live.filter { $0.category == .startup }.reduce(0) { $0 + $1.amountCents }
        var startupLeft = max(0, rules.startupCents - max(0, startupTotal - rules.startupPhaseoutCents))

        for e in live {
            var c = Self.baseShare(e, rules: rules)
            if e.category == .gifts {
                let who = e.person.trimmed.lowercased()
                let left = who.isEmpty ? rules.giftCapCents : giftLeft[who] ?? rules.giftCapCents
                c = min(c, left)
                if !who.isEmpty { giftLeft[who] = left - c }
            }
            if e.category == .startup {
                c = min(c, startupLeft)
                startupLeft -= c
            }
            share[e.id] = c
        }
        self.share = share

        var totals: [Category: CategoryTotal] = [:]
        for e in live {
            var t = totals[e.category] ?? CategoryTotal(category: e.category)
            t.spent += e.amountCents
            t.counts += share[e.id] ?? 0
            t.entries += 1
            totals[e.category] = t
        }
        categories = totals.values.sorted { ($0.counts, $0.spent, $0.category.title) > ($1.counts, $1.spent, $1.category.title) }
        firstLicenseCents = totals[.firstLicense]?.spent ?? 0
        homeOfficeCents = library.payType.usesScheduleC ? library.homeOffice[String(year)]?.bestCents(rules) ?? 0 : 0
    }

    /// An entry's share before any yearly cap.
    static func baseShare(_ e: Entry, rules: TaxRules) -> Int {
        guard !e.category.isExcluded, e.amountCents > 0 else { return 0 }
        var c = e.amountCents
        switch e.category.percentMode {
        case .none: break
        case .optional: c = Money.share(c, percent: e.workPercent ?? 100)
        case .required: c = Money.share(c, percent: e.workPercent ?? 0)
        }
        if e.category == .clientMeals || e.category == .travelMeals { c = Money.share(c, percent: rules.mealPercent) }
        return c
    }

    func counts(_ e: Entry) -> Int { share[e.id] ?? 0 }

    var total: Int { categories.reduce(homeOfficeCents) { $0 + $1.counts } }

    func total(for c: Category) -> CategoryTotal { categories.first { $0.category == c } ?? CategoryTotal(category: c) }

    /// Totals by Schedule C line, in form order.
    var lines: [LineTotal] {
        var sums: [String: Int] = [:]
        for t in categories where !t.category.line.isEmpty { sums[t.category.line, default: 0] += t.counts }
        if homeOfficeCents > 0 { sums["30"] = homeOfficeCents }
        return sums.filter { $0.value > 0 }.map { LineTotal(line: $0.key, counts: $0.value) }
            .sorted { Self.order($0.line) < Self.order($1.line) }
    }

    private static func order(_ line: String) -> Int {
        let digits = Int(line.prefix { $0.isNumber }) ?? 99
        let letter = line.last?.asciiValue.map { Int($0) } ?? 0
        return digits * 1000 + (line.last?.isLetter == true ? letter : 0)
    }

    var needingDetail: [(entry: Entry, missing: Missing)] {
        entries.reversed().compactMap { e in Missing.from(e, rules: rules).map { (e, $0) } }
    }
}
