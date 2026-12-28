import Foundation

struct Entry: Identifiable, Codable, Equatable {
    var id = UUID()
    var day: Day
    var merchant = ""
    var amountCents = 0
    var category: Category = .unsorted
    var workPercent: Int?
    var person = ""
    var note = ""
    /// Path inside the Stub folder, for example "2026/Receipts/2026-12-28 Office Depot 31.16.jpg".
    var receipt: String?
    var heldBack = false
    var billID: UUID?
    var savingID: String?
    var tripDays: Int?
    var createdAt = Date()
    var updatedAt = Date()
    var deletedAt: Date?

    init(day: Day, merchant: String = "", amountCents: Int = 0, category: Category = .unsorted) {
        self.day = day
        self.merchant = merchant
        self.amountCents = amountCents
        self.category = category
    }

    var title: String { merchant.isEmpty ? category.title : merchant }

    private enum Keys: String, CodingKey {
        case id, day, merchant, amountCents, category, workPercent, person, note, receipt, heldBack
        case billID, savingID, tripDays, createdAt, updatedAt, deletedAt
    }

    // Written out by hand so a file from an older or newer version always opens.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(UUID.self, forKey: .id)
        day = try c.decode(Day.self, forKey: .day)
        merchant = try c.decodeIfPresent(String.self, forKey: .merchant) ?? ""
        amountCents = try c.decodeIfPresent(Int.self, forKey: .amountCents) ?? 0
        category = try c.decodeIfPresent(Category.self, forKey: .category) ?? .unsorted
        workPercent = try c.decodeIfPresent(Int.self, forKey: .workPercent)
        person = try c.decodeIfPresent(String.self, forKey: .person) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        receipt = try c.decodeIfPresent(String.self, forKey: .receipt)
        heldBack = try c.decodeIfPresent(Bool.self, forKey: .heldBack) ?? false
        billID = try c.decodeIfPresent(UUID.self, forKey: .billID)
        savingID = try c.decodeIfPresent(String.self, forKey: .savingID)
        tripDays = try c.decodeIfPresent(Int.self, forKey: .tripDays)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
        deletedAt = try c.decodeIfPresent(Date.self, forKey: .deletedAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(id, forKey: .id)
        try c.encode(day, forKey: .day)
        try c.encode(merchant, forKey: .merchant)
        try c.encode(amountCents, forKey: .amountCents)
        try c.encode(category, forKey: .category)
        try c.encodeIfPresent(workPercent, forKey: .workPercent)
        if !person.isEmpty { try c.encode(person, forKey: .person) }
        if !note.isEmpty { try c.encode(note, forKey: .note) }
        try c.encodeIfPresent(receipt, forKey: .receipt)
        if heldBack { try c.encode(true, forKey: .heldBack) }
        try c.encodeIfPresent(billID, forKey: .billID)
        try c.encodeIfPresent(savingID, forKey: .savingID)
        try c.encodeIfPresent(tripDays, forKey: .tripDays)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
    }
}

/// What an entry still needs before it would hold up. Nil means nothing.
enum Missing: Equatable {
    case amount, category, percent, person, reason, trip, hotelReceipt, receipt

    var text: String {
        switch self {
        case .amount: "Add the amount"
        case .category: "Pick a category"
        case .percent: "Set your work percent"
        case .person: "Add who it was for"
        case .reason: "Add why you met"
        case .trip: "Add where and why you traveled"
        case .hotelReceipt: "Hotels always need a receipt"
        case .receipt: "Add the receipt"
        }
    }

    static func from(_ e: Entry, rules: TaxRules) -> Missing? {
        if e.savingID != nil { return nil }
        if e.category == .unsorted { return .category }
        if e.category.isExcluded { return nil }
        if e.amountCents <= 0 { return .amount }
        if e.category.percentMode == .required, e.workPercent == nil { return .percent }
        if e.category.needsPerson, e.person.trimmed.isEmpty { return .person }
        if e.category == .clientMeals, e.note.trimmed.isEmpty { return .reason }
        if e.category.needsTrip, e.note.trimmed.isEmpty { return .trip }
        let provenElsewhere = e.receipt != nil || e.heldBack || e.billID != nil || e.tripDays != nil
            || e.category == .ownedGear || e.category == .chargebacks
        if provenElsewhere { return nil }
        if e.category == .travel, CategoryGuess.looksLikeHotel(e.merchant) { return .hotelReceipt }
        return e.amountCents >= rules.receiptFromCents ? .receipt : nil
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
