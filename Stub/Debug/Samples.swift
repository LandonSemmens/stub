#if DEBUG
import PDFKit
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
        case "scan": ScanCheck()
        case "pdf", "pdf2": PDFCheck(page: name == "pdf" ? 0 : 1, store: store)
        default: EmptyView()
        }
    }
    static var isAlone: Bool { ["setup", "settings", "home", "category", "saving", "entry", "unsorted", "scan", "pdf", "pdf2"].contains(name) }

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

/// Draws a receipt lying crooked on a table, then runs it through the real scanner.
private struct ScanCheck: View {
    @Environment(Store.self) private var store
    @State private var id: UUID?

    var body: some View {
        Group {
            if let id { NavigationStack { ReviewView(id: id) } } else { ProgressView() }
        }
        .task {
            let photo = Self.photo()
            guard let scan = await Task.detached(operation: { Scanner.scan(photo: photo) }).value else { return }
            id = store.add(scan).id
        }
    }

    private static func photo() -> Data {
        let size = CGSize(width: 1500, height: 2000)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { ctx in
            UIColor(red: 0.25, green: 0.2, blue: 0.16, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: 750, y: 1000)
            ctx.cgContext.rotate(by: 0.07)
            UIColor(white: 0.96, alpha: 1).setFill()
            ctx.fill(CGRect(x: -400, y: -750, width: 800, height: 1500))
            func line(_ left: String, _ right: String = "", _ y: CGFloat, _ pt: CGFloat = 40) {
                let a: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: pt, weight: .regular), .foregroundColor: UIColor.black]
                (left as NSString).draw(at: CGPoint(x: -350, y: y), withAttributes: a)
                let w = (right as NSString).size(withAttributes: a).width
                (right as NSString).draw(at: CGPoint(x: 350 - w, y: y), withAttributes: a)
            }
            line("OFFICE DEPOT", "", -690, 64)
            line("Store 2214", "", -590)
            line("12/21/2026", "4:12 PM", -520)
            line("Copy paper", "24.99", -380)
            line("Folders", "3.79", -310)
            line("Subtotal", "28.78", -170)
            line("Sales tax", "2.38", -100)
            line("TOTAL", "$31.16", 0, 52)
            line("Cash", "40.00", 120)
            line("Change", "8.84", 190)
        }
    }
}

private struct PDFCheck: View {
    let page: Int
    let store: Store
    var body: some View {
        let data = SummaryPDF.render(store.summary(2026), pay: .contractor, savings: [("Health insurance premiums", 312_00)])
        if let p = PDFDocument(data: data)?.page(at: page) {
            Image(uiImage: p.thumbnail(of: CGSize(width: 1224, height: 1584), for: .mediaBox)).resizable().scaledToFit()
        }
    }
}
#endif
