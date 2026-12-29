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
        case "settings2": NavigationStack { SettingsView() }
        case "yearend": NavigationStack { YearEndView(year: 2026) }
        case "bank": NavigationStack { BankCheckView() }
        case "share": NavigationStack { ShareSetupView() }
        case "picker": FolderBrowser { _ in }.ignoresSafeArea()
        case "pickerlc": Samples.asInLiveContainer()
        case "crop": CropView { paper(diner, turned: false).cgImage } done: { _ in }
        case "scan": ScanCheck()
        case "pdf", "pdf2": PDFCheck(page: name == "pdf" ? 0 : 1, store: store)
        default: EmptyView()
        }
    }
    static var isAlone: Bool { ["setup", "settings", "home", "category", "saving", "entry", "unsorted", "scan", "pdf", "pdf2", "settings2", "yearend", "bank", "share", "crop", "picker", "pickerlc"].contains(name) }

    @MainActor static func store() -> Store {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("samples")
        try? FileManager.default.removeItem(at: root)
        let s = Store(root: root)
        Day.pretend = Day(2026, 12, 28)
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
        let folder = root.appendingPathComponent("2026/Receipts")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? paper(diner, on: nil).jpegData(compressionQuality: 0.8)?.write(to: folder.appendingPathComponent("Magnolia Diner.jpg"))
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
            e(10, 9, "Zoom", 15_99, .software),
            e(9, 9, "Zoom", 15_99, .software),
            e(12, 27, "Office Depot", 31_16, .supplies),
        ], l)
        return s
    }
}

/// Draws a receipt lying sideways and crooked, then runs it through the real scanner.
private struct ScanCheck: View {
    @Environment(Store.self) private var store
    @State private var id: UUID?

    var body: some View {
        Group {
            if let id { NavigationStack { ReviewView(id: id) } } else { ProgressView() }
        }
        .task {
            guard let photo = Samples.paper(turned: true).jpegData(compressionQuality: 0.9) else { return }
            guard let scan = await Task.detached(operation: { Scanner.scan(photo: photo) }).value else { return }
            id = store.add(scan).id
        }
    }
}

/// A receipt on a table, outlined by the real edge finder.
struct SampleCamera: View {
    @State private var corners: [CGPoint] = []
    private let photo = Samples.paper(Samples.diner, turned: false)

    var body: some View {
        GeometryReader { g in
            let scale = max(g.size.width / photo.size.width, g.size.height / photo.size.height)
            let w = photo.size.width * scale, h = photo.size.height * scale
            Image(uiImage: photo).resizable().frame(width: w, height: h)
                .overlay {
                    Path { p in
                        guard corners.count == 4 else { return }
                        p.addLines(corners.map { CGPoint(x: $0.x * w, y: $0.y * h) })
                        p.closeSubpath()
                    }
                    .stroke(Theme.blue, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                }
                .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .clipped().ignoresSafeArea()
        .task { if let cg = photo.cgImage { corners = Scanner.findCorners(cg) ?? [] } }
    }
}

extension Samples {
    /// Puts Apple's original where LiveContainer keeps it, so the picker is made the way it is there.
    @MainActor static func asInLiveContainer() -> some View {
        let type: AnyClass = UIDocumentPickerViewController.self
        if let m = class_getInstanceMethod(type, NSSelectorFromString("initForOpeningContentTypes:asCopy:")) {
            class_addMethod(type, LiveContainer.original, method_getImplementation(m), method_getTypeEncoding(m))
        }
        return Group {
            if LiveContainer.plainFolderPicker() == nil { Text("The LiveContainer picker wasn’t made") } else { FolderBrowser { _ in }.ignoresSafeArea() }
        }
    }

    typealias Paper = (name: String, lines: [(String, String)], total: String)
    static let depot: Paper = ("OFFICE DEPOT", [("Store 2214", ""), ("12/21/2026", "4:12 PM"), ("", ""), ("Copy paper", "24.99"), ("Folders", "3.79"), ("Subtotal", "28.78"), ("Sales tax", "2.38")], "$31.16")
    static let diner: Paper = ("MAGNOLIA DINER", [("12/28/2026", "12:14 PM"), ("", ""), ("2 Lunch plate", "27.90"), ("2 Iced tea", "6.50"), ("Tax", "3.44"), ("Tip", "6.96")], "$44.80")

    /// Crooked on a dark table, or just the paper when `on` is nil. `turned` lays it on its side.
    static func paper(_ p: Paper = depot, turned: Bool, on table: UIColor? = UIColor(red: 0.2, green: 0.18, blue: 0.15, alpha: 1)) -> UIImage {
        let size = table == nil ? CGSize(width: 800, height: 1100) : turned ? CGSize(width: 2000, height: 1500) : CGSize(width: 1500, height: 2300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            (table ?? .white).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            if table != nil { ctx.cgContext.rotate(by: turned ? .pi / 2 + 0.07 : -0.09) }
            UIColor(white: 0.95, alpha: 1).setFill()
            ctx.fill(CGRect(x: -400, y: -550, width: 800, height: 1100))
            func line(_ left: String, _ right: String, _ y: CGFloat, _ pt: CGFloat) {
                let a: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: pt, weight: .regular), .foregroundColor: UIColor.black]
                (left as NSString).draw(at: CGPoint(x: -350, y: y), withAttributes: a)
                (right as NSString).draw(at: CGPoint(x: 350 - (right as NSString).size(withAttributes: a).width, y: y), withAttributes: a)
            }
            line(p.name, "", -490, 62)
            var y: CGFloat = -380
            for l in p.lines { line(l.0, l.1, y, 40); y += 72 }
            line("TOTAL", p.total, y + 30, 52)
        }
    }

    static func paper(_ p: Paper, on table: UIColor?) -> UIImage { paper(p, turned: false, on: table) }

    static let statement = Data("""
    Transaction Date,Post Date,Description,Category,Type,Amount
    12/22/2026,12/23/2026,OFFICE DEPOT #2214 MOBILE AL,Shopping,Sale,-18.40
    12/20/2026,12/21/2026,ZOOM.US 888-799-9666,Services,Sale,-15.99
    12/19/2026,12/20/2026,TST* HARBOR GRILL 0412,Food,Sale,-38.15
    12/18/2026,12/19/2026,HAMPTON INN 334-555-0100 AL,Travel,Sale,-139.00
    12/16/2026,12/17/2026,CORNER GROCERY 88,Groceries,Sale,-64.02
    12/11/2026,12/12/2026,USPS PO 0155,Services,Sale,-9.85
    12/05/2026,12/06/2026,Payment Thank You,,Payment,200.00
    """.utf8)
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
