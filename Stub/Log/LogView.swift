import SwiftUI

/// Everything logged, newest first. Anything that needs a look sits on top.
struct LogView: View {
    @Environment(Store.self) private var store
    @State private var path: [Entry] = []
    @State private var search = ""
    @State private var searching = false
    @State private var showAll = false
    @FocusState private var typing: Bool

    private struct DayGroup: Identifiable {
        let day: Day
        let entries: [Entry]
        /// Set on the first day of an earlier month.
        var month: String?
        var id: Day { day }
    }

    private enum Look: Identifiable {
        case double(Entry), bill(Watch.MissingBill), detail(Entry, Missing)
        var id: String {
            switch self {
            case .double(let e): "d\(e.id)"
            case .bill(let b): b.id
            case .detail(let e, _): "m\(e.id)"
            }
        }
    }

    private var days: [DayGroup] {
        let s = search.trimmed
        let found = store.live.filter { e in
            s.isEmpty || [e.merchant, e.category.title, e.person, e.note, Money.plain(e.paid), Money.plain(e.amountCents)].contains { $0.localizedCaseInsensitiveContains(s) }
        }
        var out: [DayGroup] = []
        var month = Day.today.monthKey
        for (day, entries) in Dictionary(grouping: found, by: \.day).sorted(by: { $0.key > $1.key }) {
            var g = DayGroup(day: day, entries: entries.reversed())
            if day.monthKey != month { g.month = Self.name(day); month = day.monthKey }
            out.append(g)
        }
        return out
    }

    private static func name(_ d: Day) -> String {
        d.date.formatted(d.year == Day.today.year ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
    }

    private func looks(_ years: [Int: YearSummary]) -> [Look] {
        var out: [Look] = []
        var seen: Set<UUID> = []
        if store.library.warnsDoubles {
            for d in Watch.doubles(store.entries).reversed() { out.append(.double(d.copy)); seen.insert(d.copy.id) }
        }
        if store.library.warnsMissingBills { out += Watch.missingBills(store.entries, library: store.library).map { .bill($0) } }
        for y in years.values.sorted(by: { $0.year > $1.year }) {
            for m in y.needingDetail where !seen.contains(m.entry.id) { out.append(.detail(m.entry, m.missing)) }
        }
        return out
    }

    var body: some View {
        let years = Dictionary(uniqueKeysWithValues: store.years.map { ($0, store.summary($0)) })
        let looks = looks(years)
        let days = days
        NavigationStack(path: $path) {
            List {
                PageHeader(title: Self.name(.today)) {
                    IconButton(symbol: searching ? "xmark" : "magnifyingglass", label: searching ? "Close search" : "Search") {
                        searching.toggle()
                        search = ""
                    }
                }
                .quietRow(top: 8, bottom: 2)
                if searching {
                    TextField("Store, person or amount", text: $search).field().focused($typing).submitLabel(.search)
                        .task { typing = true }.quietRow(bottom: 8)
                }
                FolderNotice()
                if !looks.isEmpty, search.isEmpty {
                    VStack(spacing: 0) {
                        let shown = Array(looks.prefix(showAll ? .max : 3))
                        ForEach(shown) { l in line(l, last: l.id == shown.last?.id && looks.count <= 3) }
                        if looks.count > 3 {
                            PanelLine(last: true) { showAll.toggle() } content: {
                                Text(showAll ? "Show fewer" : "Show all \(looks.count)").foregroundStyle(Theme.blue)
                            }
                        }
                    }
                    .panel().quietRow(top: 6, bottom: 8)
                }
                ForEach(days) { g in
                    if let month = g.month {
                        Text(month).font(.figure(.title2, .bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader).quietRow(top: 30, bottom: 0)
                    }
                    Heading(g.day.spoken).row()
                    ForEach(g.entries) { e in
                        NavigationLink(value: e) { MoneyRow(e, summary: years[e.day.year], every: store.every(e)) }.slateRow()
                            .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { store.delete(e.id) } }
                    }
                }
            }
            .rootPage("Log")
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if store.live.isEmpty {
                    ContentUnavailableView("Nothing logged yet", systemImage: "camera", description: Text("Photograph a receipt on the Capture tab and it shows up here."))
                } else if days.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .navigationDestination(for: Entry.self) { ReviewView(id: $0.id, style: .later) }
        }
    }

    @ViewBuilder private func line(_ l: Look, last: Bool) -> some View {
        switch l {
        case .double(let e):
            PanelLine(last: last) { path.append(e) } content: { MoneyRow(title: e.title, detail: "Looks like the same receipt twice", cents: e.paid, warn: true) }
        case .detail(let e, let m):
            PanelLine(last: last) { path.append(e) } content: { MoneyRow(title: e.title, detail: m.text, cents: e.paid, warn: true) }
        case .bill(let b):
            Menu {
                Button("Log \(Money.text(b.last.paid)) for this month", systemImage: "plus") { path.append(log(b)) }
                Button("Log it and repeat every month", systemImage: "arrow.clockwise") {
                    let e = log(b)
                    store.setRepeats(e.id, every: .month)
                    store.toast = Toast(text: "\(e.title) now logs itself every month")
                }
                Button("Not this month", systemImage: "xmark") { store.change { $0.dismissed.insert(b.id) } }
            } label: {
                MoneyRow(title: b.last.title, detail: "No bill yet this month", cents: b.last.paid, warn: true).padding(.vertical, 12)
            }
            .overlay(alignment: .bottom) { if !last { Theme.line.frame(height: 1) } }
        }
    }

    private func log(_ b: Watch.MissingBill) -> Entry {
        var e = Entry(day: .today, merchant: b.last.merchant, amountCents: b.last.amountCents, category: b.last.category)
        e.workPercent = b.last.workPercent
        e.paidCents = b.last.paidCents
        e.note = b.last.note
        return store.add(e)
    }
}

extension MoneyRow {
    /// How an entry reads in any list: what counts, and what was paid when that's different.
    init(_ e: Entry, summary: YearSummary?, every: Bill.Every?) {
        var notes: [String] = e.merchant.isEmpty ? [] : [e.category.title]
        if let every { notes.append(every == .month ? "repeats monthly" : "repeats yearly") }
        if e.category.percentMode != .none, let p = e.workPercent, p < 100 { notes.append("\(p)% work") }
        if !e.person.isEmpty { notes.append(e.person) }
        let counts = summary?.counts(e) ?? 0
        let plain = e.category == .unsorted || e.savingID != nil || counts == e.paid
        self.init(title: e.title, detail: notes.joined(separator: ", "), cents: plain ? e.paid : counts, of: plain ? nil : e.paid)
    }
}

/// Only shows when receipts aren't reaching the folder.
struct FolderNotice: View {
    @Environment(Store.self) private var store
    @State private var picking = false

    var body: some View {
        switch store.syncState {
        case .noFolder:
            box("Receipts are only on this iPhone", "Pick a folder in iCloud Drive to keep a copy.") {
                Button("Pick a folder") { picking = true }
            }
        case .waiting(let why):
            box("Not in your folder yet", "Everything is safe on this iPhone, and Stub tries again each time you open it. \(why)") {
                Button("Try now") { Task { await store.flush() } }
                Button("Pick the folder again") { picking = true }
            }
        case .saved, .saving:
            EmptyView()
        }
    }

    private func box<Buttons: View>(_ title: String, _ detail: String, @ViewBuilder _ buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(Theme.ink)
            Text(detail).font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute)
            HStack(spacing: 20) { buttons() }
                .buttonStyle(.borderless).font(.figure(.subheadline)).foregroundStyle(Theme.blue).frame(minHeight: 44)
        }
        .padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
        .panel().quietRow(top: 6, bottom: 8).folderPicker($picking)
    }
}
