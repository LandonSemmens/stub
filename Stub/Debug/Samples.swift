#if DEBUG
import SwiftUI

/// Made-up entries for screenshots and trying the app: launch with "-screen log" and so on.
/// Uses a temporary folder, so real entries are never touched.
enum Samples {
    static let name = UserDefaults.standard.string(forKey: "screen") ?? ""
    static var requested: Bool { !name.isEmpty }

    static var tab: Screen? {
        switch name {
        case "log": .log
        case "claims": .claims
        case "taxtime": .taxTime
        default: nil
        }
    }

    /// Screens shown on their own.
    @MainActor @ViewBuilder static func alone(_ store: Store) -> some View {
        switch name {
        case "setup": SetupView {}
        case "settings": NavigationStack { SettingsView() }
        case "home": NavigationStack { HomeOfficeView(year: 2026) }
        case "category": CategoryPicker(current: .leads) { _ in }
        case "saving": NavigationStack { SavingDetail(saving: BigSaving.all[1], year: 2026) }
        case "entry": NavigationStack { ReviewView(id: store.live.first { $0.category == .phoneInternet }!.id, style: .later) }
        case "unsorted": ReviewView(id: store.live.first { $0.category == .unsorted }!.id)
        default: EmptyView()
        }
    }
    static var isAlone: Bool { ["setup", "settings", "home", "category", "saving", "entry", "unsorted"].contains(name) }

    @MainActor static func store() -> Store {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("samples")
        try? FileManager.default.removeItem(at: root)
        let s = Store(root: root)
        var l = Library()
        l.percents = ["phoneInternet": 70]
        if name != "home" { l.hidden = [:] } else { l.homeOffice["2026"] = HomeOffice(feet: 120, months: 12, homeFeet: 1400, monthlyCostCents: 145_000) }
        let phone = Bill(merchant: "Verizon", amountCents: 85_00, category: .phoneInternet, workPercent: 70, start: Day(2026, 10, 27), loggedThrough: Day(2026, 12, 27))
        l.bills = [phone]

        func e(_ m: Int, _ d: Int, _ who: String, _ cents: Int, _ c: Category, person: String = "", note: String = "", paper: Bool = true) -> Entry {
            var x = Entry(day: Day(2026, m, d), merchant: who, amountCents: cents, category: c)
            x.person = person
            x.note = note
            if paper { x.receipt = "2026/Receipts/\(who).jpg" }
            if c == .phoneInternet { x.workPercent = 70; x.billID = phone.id }
            return x
        }
        s.loadSamples([
            e(12, 28, "Magnolia Diner", 44_80, .clientMeals, person: "Dana Whitfield", note: "Policy review"),
            e(12, 28, "Office Depot", 31_16, .supplies),
            e(12, 28, "City Garage", 8_00, .parking, paper: false),
            e(12, 27, "Lead order", 120_00, .leads),
            e(12, 27, "Verizon", 85_00, .phoneInternet, paper: false),
            e(12, 26, "Corner Market", 23_75, .unsorted),
            e(12, 18, "Hampton Inn", 139_00, .travel, note: "Montgomery, sales meeting", paper: false),
            e(12, 15, "Bluebird Gifts", 32_00, .gifts, person: "Sam Ortiz"),
            e(12, 12, "Harbor Grill", 61_20, .clientMeals),
            e(12, 3, "Vistaprint", 74_50, .leads),
            e(11, 27, "Verizon", 85_00, .phoneInternet, paper: false),
            e(11, 20, "Lead order", 240_00, .leads),
            e(11, 9, "Zoom", 15_99, .software),
            e(10, 27, "Verizon", 85_00, .phoneInternet, paper: false),
            e(10, 14, "State license renewal", 80_00, .licenses),
            e(9, 2, "Exam prep course", 199_00, .firstLicense),
        ], l)
        return s
    }
}
#endif
