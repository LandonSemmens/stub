import SwiftUI

/// Everything a preparer needs, in one folder.
struct TaxTimeView: View {
    @Environment(Store.self) private var store
    @State private var year = Day.today.year
    @State private var working = false
    @State private var sending: Package?

    private struct Package: Identifiable { let id = UUID(); let url: URL }

    var body: some View {
        let s = store.summary(year)
        let pay = store.library.payType
        let missing = s.needingDetail.count
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Money.text(s.total)).font(.figure(.largeTitle, .bold)).monospacedDigit().foregroundStyle(Theme.blue)
                        Text(pay.usesScheduleC ? "in write-offs. This lowers the income you’re taxed on. It isn’t the amount you get back."
                             : "in job expenses. They count only in Alabama, only if you itemize, and only the part above 2% of your income.")
                            .font(.subheadline).foregroundStyle(Theme.mute)
                    }
                    .padding(.bottom, 8).listRowSeparator(.hidden).slateRow()
                    Button { Task { await prepare(s) } } label: {
                        if working { ProgressView().tint(Theme.onBlue) } else { Label("Send to a tax preparer", systemImage: "square.and.arrow.up") }
                    }
                    .buttonStyle(MainButton()).disabled(working || (s.entries.isEmpty && s.total == 0))
                    .listRowSeparator(.hidden).slateRow()
                    Text("One file with a summary PDF, a spreadsheet and every receipt.\(missing == 0 ? "" : " \(missing) \(missing == 1 ? "entry still needs" : "entries still need") a detail. They’re at the top of your Log.")")
                        .font(.footnote).foregroundStyle(Theme.mute).listRowSeparator(.hidden).slateRow()
                }
                if !s.lines.isEmpty {
                    Section {
                        ForEach(s.lines) { l in
                            MoneyRow(title: l.title, detail: pay.usesScheduleC ? "Line \(l.line)" : "", cents: l.counts).slateRow()
                        }
                    } header: { Heading(pay.usesScheduleC ? "Schedule C" : "By type") }
                }
                if s.firstLicenseCents > 0 {
                    Section {
                        MoneyRow(title: "First license costs", detail: "The rules are disputed. Ask your preparer whether to claim it.", cents: s.firstLicenseCents).slateRow()
                    } header: { Heading("Not in the total") }
                }
                Section {
                    ForEach(TaxNotes.alabama(pay), id: \.self) { Text($0).font(.subheadline).foregroundStyle(Theme.ink).slateRow() }
                } header: { Heading("Alabama return") }
                if !TaxRules.isExact(year) {
                    Text("Limits for \(String(year)) aren’t in this version, so \(String(s.rules.year)) limits are used.")
                        .font(.footnote).foregroundStyle(Theme.amber).slateRow()
                }
                Text("Stub adds up what you log. It isn’t tax advice, so have a preparer check the return.")
                    .font(.footnote).foregroundStyle(Theme.mute).slateRow()
            }
            .slateList()
            .navigationTitle("Tax time")
            .toolbar {
                if store.years.count > 1 { ToolbarItem(placement: .topBarTrailing) { YearMenu(year: $year) } }
                ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
            }
            .sheet(item: $sending) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        }
    }

    private func prepare(_ s: YearSummary) async {
        working = true
        defer { working = false }
        let pdf = SummaryPDF.render(s, pay: store.library.payType, savings: savings)
        _ = store.saveSummary(pdf, year: year)
        var receipts: [URL] = []
        var absent = 0
        for path in store.live.filter({ $0.day.year == year }).compactMap(\.receipt) {
            if let u = await store.receiptFile(path) { receipts.append(u) } else { absent += 1 }
        }
        let files = receipts, sheet = Spreadsheet.csv(s), y = year
        do {
            let zip = try await Task.detached { try Self.pack(year: y, pdf: pdf, sheet: sheet, receipts: files) }.value
            if absent > 0 { store.toast = Toast(text: "\(absent) \(absent == 1 ? "receipt" : "receipts") couldn’t be reached and \(absent == 1 ? "isn’t" : "aren’t") included") }
            sending = Package(url: zip)
        } catch { store.problem = "Couldn’t make the file: \(error.localizedDescription)" }
    }

    private var savings: [(String, Int)] {
        BigSaving.all.compactMap { b in
            let sum = store.live.filter { $0.savingID == b.id && $0.day.year == year }.reduce(0) { $0 + $1.amountCents }
            return sum > 0 ? (b.title, sum) : nil
        }
    }

    /// iOS zips a folder by itself when it's read "for uploading".
    nonisolated private static func pack(year: Int, pdf: Data, sheet: Data, receipts: [URL]) throws -> URL {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("send")
        try? fm.removeItem(at: base)
        let folder = base.appendingPathComponent("Taxes \(year)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try pdf.write(to: folder.appendingPathComponent("Tax summary \(year).pdf"))
        try sheet.write(to: folder.appendingPathComponent("Write-offs \(year).csv"))
        for r in receipts { // Keeps "Receipts" and "Other documents" apart.
            let kind = folder.appendingPathComponent(r.deletingLastPathComponent().lastPathComponent)
            try fm.createDirectory(at: kind, withIntermediateDirectories: true)
            try fm.copyItem(at: r, to: kind.appendingPathComponent(r.lastPathComponent))
        }
        let out = base.appendingPathComponent("Taxes \(year).zip")
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordination) { zip in
            do { try fm.copyItem(at: zip, to: out) } catch { failure = error }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
        return out
    }
}

enum TaxNotes {
    static func alabama(_ pay: PayType) -> [String] {
        let both = ["Federal income tax you paid during the year lowers your Alabama income. It goes on Form 40, line 12."]
        guard pay.usesScheduleC else {
            return ["Job expenses go on Alabama Schedule A, line 20. Only the part above 2% of your income counts."] + both
        }
        var out = ["Alabama uses the same Schedule C, so these write-offs count there too."] + both
        if pay == .contractor { out.append("Self-employment tax you paid during the year counts in Alabama if you itemize.") }
        return out + ["The federal 20% business income deduction doesn’t count in Alabama."]
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
