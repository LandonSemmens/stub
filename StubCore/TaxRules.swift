import Foundation

/// The limits that change from year to year. For a new tax year, add one more entry to `all`.
struct TaxRules {
    let year: Int
    let mealPercent: Int
    let giftCapCents: Int
    let homeOfficeCentsPerFoot: Int
    let homeOfficeMaxFeet: Int
    let instantItemCents: Int
    let startupCents: Int
    let startupPhaseoutCents: Int
    let receiptFromCents: Int
    let mealsDailyRateCents: Int

    /// Sources: 2026 Schedule C instructions; Publication 463; GSA standard meals rate.
    static let all: [TaxRules] = [
        TaxRules(year: 2026, mealPercent: 50, giftCapCents: 25_00, homeOfficeCentsPerFoot: 5_00,
                 homeOfficeMaxFeet: 300, instantItemCents: 2_500_00, startupCents: 5_000_00,
                 startupPhaseoutCents: 50_000_00, receiptFromCents: 75_00, mealsDailyRateCents: 68_00),
    ]

    /// The rules for a year, or the closest year on file.
    static func forYear(_ year: Int) -> TaxRules {
        all.min { abs($0.year - year) < abs($1.year - year) }!
    }

    static func isExact(_ year: Int) -> Bool { all.contains { $0.year == year } }

    /// The daily meals rate for a trip: three quarters on the first and last day.
    func dailyMeals(days: Int, rateCents: Int? = nil) -> Int {
        let rate = rateCents ?? mealsDailyRateCents
        guard days > 0 else { return 0 }
        let quarters = days == 1 ? 3 : (days - 2) * 4 + 6
        return (rate * quarters + 2) / 4
    }
}

/// How the work is paid. It decides which returns the write-offs count on.
enum PayType: String, Codable, CaseIterable, Identifiable {
    case contractor, statutory, employee
    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        self = PayType(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .contractor
    }

    var title: String {
        switch self {
        case .contractor: "1099"
        case .statutory: "W-2, statutory employee"
        case .employee: "Regular W-2"
        }
    }

    var detail: String {
        switch self {
        case .contractor: "You get a 1099-NEC. Work write-offs count on both returns."
        case .statutory: "Box 13 on your W-2 is checked. Work write-offs count on both returns."
        case .employee: "Job expenses count only in Alabama, only if you itemize, and only the part above 2% of your income."
        }
    }

    /// Schedule C is where a contractor or a statutory employee takes work write-offs.
    var usesScheduleC: Bool { self != .employee }
}
