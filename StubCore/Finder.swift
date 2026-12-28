import Foundation

/// Write-offs a life insurance agent can usually take. Any with nothing logged shows as "Not claimed yet".
struct Finder: Identifiable {
    enum Target: Equatable { case category(Category), homeOffice, heldBack }
    let id: String
    let title: String
    let hint: String
    let detail: String
    let target: Target

    init(_ id: String, _ title: String, _ hint: String, _ detail: String, _ target: Target) {
        self.id = id; self.title = title; self.hint = hint; self.detail = detail; self.target = target
    }

    static let all: [Finder] = [
        Finder("home", "Home office", "Up to $1,500, no bills to save",
               "A space at home you use only and regularly for this work, and nowhere else you do most of your admin work. A desk in a room you also use for other things doesn’t count.", .homeOffice),
        Finder("held", "Taken out of your commissions", "E&O, leads or fees held back before you’re paid",
               "Look at a commission statement for charges taken out before you were paid. They count if your 1099 shows the amount before they came out. Log each one and turn on “Held back from my commission”.", .heldBack),
        Finder("phone", "Phone and internet", "The work share of each bill",
               "Enter one bill, set your work percent, and turn on Repeats monthly. After that it logs itself.", .category(.phoneInternet)),
        Finder("gear", "Gear you already owned", "A laptop or phone you now use for work",
               "Enter what it was worth the day you started using it for work, or what you paid if that’s less. Then set the work percent. Take a photo of it for your records.", .category(.ownedGear)),
        Finder("carloan", "Car loan interest", "Its own line, even with the mileage rate",
               "Your lender’s yearly statement shows the interest. Only the work share counts here. The rest may count on your personal return.", .category(.carLoanInterest)),
        Finder("cartax", "Car property tax", "The value-based part of your tag bill",
               "Your tag receipt shows the part based on the car’s value. The work share counts, even with the mileage rate.", .category(.carTax)),
        Finder("eo", "E&O insurance", "Check your commission statement",
               "It’s often taken out of your commission, so there’s no bill. It still counts.", .category(.eo)),
        Finder("leads", "Leads and advertising", "Lead orders, cards, flyers",
               "Lead orders, business cards, flyers, ads and your website all count in full.", .category(.leads)),
        Finder("software", "Software", "CRM, dialer, Zoom, cloud storage",
               "Enter each one once and turn on Repeats monthly.", .category(.software)),
        Finder("license", "License and state fees", "Renewals and other states",
               "Renewals, licenses in other states, appointment fees and a city business license.", .category(.licenses)),
        Finder("ce", "Continuing education", "CE, sales training, books",
               "Courses and books that keep up or improve the skills you already work with.", .category(.education)),
        Finder("parking", "Parking and tolls", "On top of your mileage rate",
               "Your mileage rate doesn’t cover these, so log them here.", .category(.parking)),
        Finder("supplies", "Supplies and postage", "Paper, ink, stamps",
               "Small purchases add up. Photograph them as you go.", .category(.supplies)),
        Finder("startup", "Start-up costs", "What you spent before your first day",
               "Costs of getting the business ready before you opened. Up to $5,000 counts in your first year.", .category(.startup)),
        Finder("charge", "Commission chargebacks", "Commission you paid back",
               "If a policy lapsed and the company took commission back after you were taxed on it, that counts.", .category(.chargebacks)),
        Finder("fees", "Bank and card fees", "Business account and payment fees",
               "Monthly fees and payment processing on an account you use for work.", .category(.bankFees)),
        Finder("cpa", "Accountant and legal", "The business part of tax prep",
               "Ask your preparer to put the business part on its own line of the bill.", .category(.accountant)),
    ]

    func isClaimed(_ s: YearSummary) -> Bool {
        switch target {
        case .homeOffice: s.homeOfficeCents > 0
        case .heldBack: s.entries.contains { $0.heldBack }
        case .category(let c): s.total(for: c).entries > 0
        }
    }

    static func unclaimed(_ s: YearSummary, library: Library) -> [Finder] {
        let hidden = Set(library.hidden[String(s.year)] ?? [])
        return all.filter { f in
            if hidden.contains(f.id) || f.isClaimed(s) { return false }
            return library.payType.usesScheduleC || (f.id != "home" && f.id != "startup")
        }
    }
}

/// Lower your tax, but aren't work expenses. The app keeps the number and the paper.
struct BigSaving: Identifiable {
    let id: String
    let title: String
    let hint: String
    let federal: String
    let alabama: String
    var needsScheduleC = false

    static let all: [BigSaving] = [
        BigSaving(id: "health", title: "Health insurance premiums", hint: "Health, dental and vision you pay for",
                  federal: "Counts in full, up to your profit, for months you couldn’t get a subsidized plan through a job or a spouse’s job. Statutory employees should check with a preparer.",
                  alabama: "Same as federal.", needsScheduleC: true),
        BigSaving(id: "retire", title: "SEP-IRA or solo 401(k)", hint: "Up to $72,000 for 2026",
                  federal: "The SEP limit depends on your profit. A solo 401(k) lets you put in up to $24,500 of your own pay first, which helps when profit is lower.",
                  alabama: "The state booklet allows SEP contributions. Ask about a solo 401(k).", needsScheduleC: true),
        BigSaving(id: "ira", title: "Traditional IRA", hint: "Up to $7,500 for 2026",
                  federal: "Income limits apply if you or a spouse has a plan at work.", alabama: "Same as federal."),
        BigSaving(id: "hsa", title: "Health savings account", hint: "$4,400 single, $8,750 family for 2026",
                  federal: "Bronze and Catastrophic marketplace plans now qualify.",
                  alabama: "Counts, if it wasn’t already taken out before tax."),
        BigSaving(id: "qbi", title: "Business income deduction", hint: "20% of your net business income",
                  federal: "Your preparer or tax software works this out. Insurance agents aren’t in the restricted group. It’s at least $400 if you have $1,000 or more of this income.",
                  alabama: "Doesn’t count.", needsScheduleC: true),
        BigSaving(id: "setax", title: "Self-employment tax", hint: "Half on federal, all of it in Alabama",
                  federal: "Half counts automatically. Statutory employees don’t owe this tax.",
                  alabama: "What you paid during the year counts if you itemize.", needsScheduleC: true),
        BigSaving(id: "fedtax", title: "Federal income tax you paid", hint: "Lowers your Alabama income",
                  federal: "Doesn’t count.", alabama: "Counts on Form 40, line 12."),
        BigSaving(id: "carloan", title: "Car loan interest, personal share", hint: "Up to $10,000",
                  federal: "For a new car built in the US, bought with a loan after 2024. Don’t count the work share twice.",
                  alabama: "Counts if you itemize."),
        BigSaving(id: "saver", title: "Saver’s Credit", hint: "For putting money toward retirement",
                  federal: "For 2026 income up to $40,250 single, $60,375 head of household or $80,500 married filing jointly.",
                  alabama: "Doesn’t count."),
        BigSaving(id: "overtime", title: "Overtime pay from a W-2 job", hint: "Up to $1,000 in Alabama, 2026 to 2028",
                  federal: "Has its own separate rule. Ask your preparer.", alabama: "Up to $1,000 counts."),
    ]

    static func list(for pay: PayType) -> [BigSaving] { all.filter { pay.usesScheduleC || !$0.needsScheduleC } }
}
