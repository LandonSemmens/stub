import Foundation

enum Category: String, CaseIterable, Identifiable, Hashable {
    // Selling
    case leads, clientMeals, gifts, contractHelp, commissionsPaid
    // Staying licensed
    case licenses, education, eo, dues, firstLicense
    // Office and tools
    case phoneInternet, software, supplies, equipment, ownedGear, officeRent, repairs
    // On the road
    case parking, travel, travelMeals, conventions, carLoanInterest, carTax
    // Money and professional
    case chargebacks, bankFees, interest, accountant, startup
    // Doesn't count
    case carCosts, clothing, entertainment, notBusiness
    // Housekeeping
    case unsorted, personalSaving

    var id: String { rawValue }

    enum Group: String, CaseIterable, Identifiable {
        case selling = "Selling", licensed = "Staying licensed", office = "Office and tools"
        case road = "On the road", money = "Money and professional", never = "Doesn’t count"
        var id: String { rawValue }
        var categories: [Category] { Category.allCases.filter { $0.group == self } }
    }

    /// Whether an entry needs a work percent.
    enum PercentMode { case none, optional, required }

    var group: Group? {
        switch self {
        case .leads, .clientMeals, .gifts, .contractHelp, .commissionsPaid: .selling
        case .licenses, .education, .eo, .dues, .firstLicense: .licensed
        case .phoneInternet, .software, .supplies, .equipment, .ownedGear, .officeRent, .repairs: .office
        case .parking, .travel, .travelMeals, .conventions, .carLoanInterest, .carTax: .road
        case .chargebacks, .bankFees, .interest, .accountant, .startup: .money
        case .carCosts, .clothing, .entertainment, .notBusiness: .never
        case .unsorted, .personalSaving: nil
        }
    }

    var title: String {
        switch self {
        case .leads: "Leads and advertising"
        case .clientMeals: "Client meal"
        case .gifts: "Client gift"
        case .contractHelp: "Contract help"
        case .commissionsPaid: "Commissions you pay"
        case .licenses: "License and state fees"
        case .education: "Continuing education"
        case .eo: "E&O insurance"
        case .dues: "Dues and subscriptions"
        case .firstLicense: "First license costs"
        case .phoneInternet: "Phone and internet"
        case .software: "Software"
        case .supplies: "Supplies and postage"
        case .equipment: "Equipment"
        case .ownedGear: "Gear you already owned"
        case .officeRent: "Office or booth rent"
        case .repairs: "Repairs"
        case .parking: "Parking and tolls"
        case .travel: "Travel"
        case .travelMeals: "Travel meal"
        case .conventions: "Conventions and training"
        case .carLoanInterest: "Car loan interest"
        case .carTax: "Car property tax"
        case .chargebacks: "Commission chargebacks"
        case .bankFees: "Bank and card fees"
        case .interest: "Business interest"
        case .accountant: "Accountant and legal"
        case .startup: "Start-up costs"
        case .carCosts: "Gas and car costs"
        case .clothing: "Clothing"
        case .entertainment: "Entertainment"
        case .notBusiness: "Not business"
        case .unsorted: "No category yet"
        case .personalSaving: "Bigger savings"
        }
    }

    /// Schedule C line (2026 form).
    var line: String {
        switch self {
        case .leads: "8"
        case .parking: "9"
        case .commissionsPaid: "10"
        case .contractHelp: "11"
        case .ownedGear: "13"
        case .eo: "15"
        case .carLoanInterest: "16b"
        case .interest: "16c"
        case .accountant: "17"
        case .supplies: "18"
        case .officeRent: "20b"
        case .repairs: "21"
        case .licenses, .carTax: "23"
        case .travel: "24a"
        case .clientMeals, .travelMeals: "24b"
        case .phoneInternet: "25"
        case .gifts, .education, .dues, .software, .equipment, .conventions, .chargebacks, .bankFees, .startup: "27b"
        case .firstLicense, .carCosts, .clothing, .entertainment, .notBusiness, .unsorted, .personalSaving: ""
        }
    }

    static func lineTitle(_ line: String) -> String {
        switch line {
        case "8": "Advertising"
        case "9": "Car and truck: parking and tolls only"
        case "10": "Commissions and fees"
        case "11": "Contract labor"
        case "13": "Depreciation"
        case "15": "Insurance"
        case "16b": "Vehicle loan interest"
        case "16c": "Other interest"
        case "17": "Legal and professional"
        case "18": "Office expense"
        case "20b": "Rent"
        case "21": "Repairs and maintenance"
        case "23": "Taxes and licenses"
        case "24a": "Travel"
        case "24b": "Meals"
        case "25": "Utilities"
        case "27b": "Other expenses"
        case "30": "Business use of home"
        default: ""
        }
    }

    var symbol: String {
        switch self {
        case .leads: "megaphone"
        case .clientMeals, .travelMeals: "fork.knife"
        case .gifts: "gift"
        case .contractHelp: "person.2"
        case .commissionsPaid: "arrow.triangle.branch"
        case .licenses: "checkmark.seal"
        case .education, .firstLicense: "graduationcap"
        case .eo: "shield"
        case .dues: "newspaper"
        case .phoneInternet: "phone"
        case .software: "app.dashed"
        case .supplies: "shippingbox"
        case .equipment: "laptopcomputer"
        case .ownedGear: "laptopcomputer.and.iphone"
        case .officeRent: "building.2"
        case .repairs: "wrench.and.screwdriver"
        case .parking: "parkingsign"
        case .travel: "bed.double"
        case .conventions: "person.3"
        case .carLoanInterest, .carTax: "car"
        case .chargebacks: "arrow.uturn.backward"
        case .bankFees: "creditcard"
        case .interest: "percent"
        case .accountant: "text.book.closed"
        case .startup: "flag"
        case .carCosts: "fuelpump"
        case .clothing: "tshirt"
        case .entertainment: "ticket"
        case .notBusiness: "person"
        case .unsorted: "questionmark"
        case .personalSaving: "plus.circle"
        }
    }

    var percentMode: PercentMode {
        switch self {
        case .phoneInternet, .carLoanInterest, .carTax, .ownedGear: .required
        case .software, .equipment, .repairs, .bankFees, .interest, .accountant: .optional
        default: .none
        }
    }

    /// Can never add to the total.
    var isExcluded: Bool { group == .never || self == .firstLicense || self == .unsorted || self == .personalSaving }

    var needsPerson: Bool { self == .clientMeals || self == .gifts }
    var needsTrip: Bool { self == .travel || self == .travelMeals }

    /// One or two plain sentences: what goes here, and the limit.
    var rule: String {
        switch self {
        case .leads: "Lead orders, business cards, flyers, ads, your website. All of it counts."
        case .clientMeals: "Meals are half deductible. You have to be there, with a client, prospect or business contact."
        case .gifts: "Up to $25 per person per year. Wrapping and mailing don’t use up the $25."
        case .contractHelp: "Appointment setters, assistants, designers. If you pay one person $2,000 or more in a year, a 1099-NEC is due."
        case .commissionsPaid: "Splits you pay another licensed agent. All of it counts."
        case .licenses: "Renewals, other states’ licenses, appointment fees, city business license. All of it counts."
        case .education: "CE courses, sales training and books in the field you already work in. All of it counts."
        case .eo: "Errors and omissions and business liability. All of it counts, even when it’s taken out of your commission."
        case .dues: "Trade groups, chamber of commerce, industry publications. Social and country clubs don’t count."
        case .firstLicense: "Pre-licensing, your first exam, fingerprints. The rules are disputed, so this stays out of your total. Ask a tax preparer."
        case .phoneInternet: "Only the work share counts. Use a percent you can explain."
        case .software: "CRM, dialer, Zoom, cloud storage. The work share counts."
        case .supplies: "Paper, ink, folders, stamps, shipping. All of it counts."
        case .equipment: "Items up to $2,500 each can be written off at once. Tell your preparer about anything bigger."
        case .ownedGear: "Something you owned and now use for work. Enter what it was worth the day you switched, or what you paid if that’s less."
        case .officeRent: "Desk fees, coworking, event booths. All of it counts."
        case .repairs: "Fixing work equipment. The work share counts."
        case .parking: "Counts in full, on top of your mileage rate. Parking at your own office doesn’t count."
        case .travel: "Hotel, flights, rental car and rides on overnight work trips. Every hotel needs a receipt."
        case .travelMeals: "Half of what you spent, or half of the government’s daily rate with no meal receipts."
        case .conventions: "Fees for conventions and training in your field. Log the hotel and flights under Travel."
        case .carLoanInterest: "The work share of the interest counts, even if you use the mileage rate."
        case .carTax: "The part of your tag bill based on the car’s value. The work share counts, even with the mileage rate."
        case .chargebacks: "Commission you paid back after a policy lapsed. If it’s over $3,000, ask your preparer about the credit instead."
        case .bankFees: "Business account and payment fees. The work share counts."
        case .interest: "Interest on work purchases. The work share counts."
        case .accountant: "The business part of tax prep, and contract review."
        case .startup: "What you spent before your first day in business. Up to $5,000 counts in your first year. The rest is spread over 15 years."
        case .carCosts: "Your mileage rate already covers gas, repairs and car insurance. Claiming both isn’t allowed."
        case .clothing: "Clothes you could wear anywhere don’t count, even suits you only wear to work."
        case .entertainment: "Tickets, golf and hunting don’t count. Food does if it’s on a separate bill."
        case .notBusiness: "Kept in your log, left out of your total."
        case .unsorted: "Pick a category so it counts."
        case .personalSaving: "Not a work expense, but it still lowers your tax."
        }
    }

    /// Close alternatives, offered as one-tap fixes after a scan.
    var alternatives: [Category] {
        switch self {
        case .clientMeals: [.travelMeals, .gifts, .notBusiness]
        case .travelMeals: [.clientMeals, .notBusiness]
        case .gifts: [.clientMeals, .leads, .notBusiness]
        case .supplies: [.equipment, .leads, .gifts, .notBusiness]
        case .equipment: [.supplies, .software, .notBusiness]
        case .software: [.leads, .phoneInternet, .notBusiness]
        case .travel: [.conventions, .parking, .notBusiness]
        case .parking: [.travel, .notBusiness]
        case .licenses: [.firstLicense, .education, .notBusiness]
        case .firstLicense: [.licenses, .education, .notBusiness]
        case .education: [.firstLicense, .conventions, .notBusiness]
        case .carCosts: [.travel, .parking, .notBusiness]
        case .leads: [.software, .supplies, .notBusiness]
        case .unsorted: [.supplies, .clientMeals, .leads, .gifts, .equipment, .notBusiness]
        default: [.supplies, .leads, .notBusiness]
        }
    }
}

/// Categories saved by a newer version of the app read as "no category yet" instead of failing.
extension Category: Codable {
    init(from decoder: Decoder) throws {
        self = Category(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unsorted
    }
}
