import Foundation

enum CategoryGuess {
    /// Store names. Only checked against the name on the receipt.
    private static let stores: [(Category, [String])] = [
        (.parking, ["parking", "garage", "parkmobile", "paybyphone", "toll", "tolls"]),
        (.travel, hotels + ["delta air", "delta airlines", "american airlines", "southwest airlines", "united airlines",
                            "uber", "lyft", "hertz", "avis", "enterprise rent", "enterprise rent-a-car", "expedia", "booking.com"]),
        (.carCosts, ["shell", "exxon", "chevron", "texaco", "marathon", "murphy usa", "circle k", "racetrac", "raceway", "bp",
                     "valero", "autozone", "o'reilly", "advance auto", "jiffy lube", "firestone", "discount tire", "geico", "car wash"]),
        (.supplies, ["office depot", "officemax", "staples", "usps", "united states postal service", "us post office",
                     "ups store", "fedex", "fedex office"]),
        (.equipment, ["best buy", "apple store", "micro center", "newegg"]),
        (.software, ["zoom", "adobe", "microsoft", "openai", "anthropic", "dropbox", "canva", "ringcentral", "calendly",
                     "docusign", "intuit", "quickbooks", "google workspace", "phoneburner", "mojo dialer"]),
        (.phoneInternet, ["verizon", "at&t", "t-mobile", "xfinity", "comcast", "spectrum", "c spire", "mediacom", "cricket wireless"]),
        (.leads, ["vistaprint", "facebook ads", "meta platforms", "google ads", "moo", "godaddy", "squarespace", "wix"]),
        (.licenses, ["nipr", "sircon", "department of insurance", "dept of insurance", "secretary of state"]),
        (.firstLicense, ["pearson vue", "prometric", "examfx", "xcel solutions", "identogo", "fieldprint"]),
        (.education, ["webce", "kaplan financial", "the american college"]),
        (.eo, ["calsurance", "napa benefits"]),
        (.clientMeals, ["restaurant", "grill", "cafe", "café", "diner", "coffee", "bbq", "barbecue", "pizza", "pizzeria", "steakhouse",
                        "bistro", "bakery", "deli", "tavern", "kitchen", "cantina", "sushi", "taqueria", "starbucks", "chick-fil-a",
                        "mcdonald's", "panera", "chili's", "applebee's", "olive garden", "cracker barrel", "waffle house",
                        "wendy's", "subway", "zaxby's", "whataburger", "texas roadhouse", "outback", "dunkin"]),
    ]

    /// Words that give it away anywhere on the receipt.
    private static let words: [(Category, [String])] = [
        (.firstLicense, ["pre-licensing", "prelicensing", "pre licensing", "licensing exam", "fingerprinting"]),
        (.eo, ["errors and omissions", "errors & omissions", "e&o"]),
        (.education, ["continuing education", "ce credits", "ce course"]),
        (.licenses, ["license renewal", "producer license", "business license"]),
        (.leads, ["leads", "business cards", "flyers"]),
        (.carCosts, ["unleaded", "gallons", "price/gal", "diesel", "oil change"]),
        (.travel, ["room charge", "check-out", "checkout date", "nights", "boarding"]),
        (.clientMeals, ["guests", "server", "dine in", "gratuity", "entree"]),
        (.parking, ["parking"]),
    ]

    private static let hotels = ["hotel", "motel", "inn", "suites", "marriott", "hilton", "hampton", "hyatt", "holiday inn",
                                 "courtyard", "fairfield", "la quinta", "best western", "comfort inn", "embassy suites", "sheraton",
                                 "westin", "airbnb", "vrbo", "lodge", "resort"]

    static func looksLikeHotel(_ merchant: String) -> Bool {
        let m = normal(merchant)
        return hotels.contains { m.hasWord($0) }
    }

    static func guess(merchant: String, text: String) -> Category? {
        let m = normal(merchant), t = normal(text)
        for (c, names) in stores where names.contains(where: { m.hasWord($0) }) { return c }
        for (c, names) in words where names.contains(where: { t.hasWord($0) }) { return c }
        return nil
    }

    /// The newest entry from the same store decides, so one correction sticks.
    static func learned(merchant: String, from entries: [Entry]) -> Entry? {
        let key = normal(merchant)
        guard !key.isEmpty else { return nil }
        return entries.filter { $0.deletedAt == nil && $0.savingID == nil && $0.category != .unsorted && normal($0.merchant) == key }
            .max { $0.updatedAt < $1.updatedAt }
    }

    private static func normal(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "’", with: "'").trimmed }

    /// Categories for the typing screen: what you use most, then sensible defaults.
    static func favorites(from entries: [Entry], limit: Int = 6) -> [Category] {
        var uses: [Category: Int] = [:]
        for e in entries where e.deletedAt == nil && e.billID == nil && e.savingID == nil
            && !e.category.isExcluded { uses[e.category, default: 0] += 1 }
        let defaults: [Category] = [.parking, .supplies, .clientMeals, .leads, .gifts, .travelMeals, .software]
        let used = uses.filter { $0.value > 1 }.sorted { ($0.value, $1.key.title) > ($1.value, $0.key.title) }.map(\.key)
        var out: [Category] = []
        for c in used + defaults where !out.contains(c) { out.append(c) }
        return Array(out.prefix(limit))
    }
}
