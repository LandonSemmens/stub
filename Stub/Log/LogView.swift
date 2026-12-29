import SwiftUI

/// Everything logged, newest first. Anything missing proof sits on top.
struct LogView: View {
    @Environment(Store.self) private var store
    @State private var search = ""
    @State private var showAll = false

    private struct DayGroup: Identifiable { let day: Day; let entries: [Entry]; var id: Day { day } }

    private var days: [DayGroup] {
        let s = search.trimmed
        let found = store.live.filter { e in
            s.isEmpty || [e.merchant, e.category.title, e.person, e.note, Money.plain(e.amountCents)].contains { $0.localizedCaseInsensitiveContains(s) }
        }
        return Dictionary(grouping: found, by: \.day).map { DayGroup(day: $0.key, entries: $0.value.reversed()) }.sorted { $0.day > $1.day }
    }

    var body: some View {
        let years = Dictionary(uniqueKeysWithValues: store.years.map { ($0, store.summary($0)) })
        let missing = years.values.sorted { $0.year > $1.year }.flatMap(\.needingDetail)
        NavigationStack {
            List {
                FolderNotice()
                if !missing.isEmpty, search.isEmpty {
                    Section {
                        ForEach(missing.prefix(showAll ? .max : 3), id: \.entry.id) { m in
                            row(m.entry, MoneyRow(title: m.entry.title, detail: m.missing.text, cents: m.entry.amountCents, warn: true)).panelRow()
                        }
                        if missing.count > 3 {
                            Button(showAll ? "Show fewer" : "Show all \(missing.count)") { showAll.toggle() }.foregroundStyle(Theme.blue).panelRow()
                        }
                    } header: { Heading("Needs a detail") }
                }
                ForEach(days) { g in
                    Section {
                        ForEach(g.entries) { e in row(e, line(e, years[e.day.year])).slateRow() }
                    } header: { Heading(g.day.spoken + (g.day.year == Day.today.year ? "" : ", \(String(g.day.year))")) }
                }
            }
            .slateList()
            .overlay {
                if store.live.isEmpty {
                    ContentUnavailableView("Nothing logged yet", systemImage: "camera",
                                           description: Text("Photograph a receipt on the Capture tab and it shows up here."))
                } else if days.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .searchable(text: $search, prompt: "Store, person or amount")
            .navigationTitle("Log")
            .navigationDestination(for: Entry.self) { ReviewView(id: $0.id, style: .later) }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
        }
    }

    private func row(_ e: Entry, _ content: MoneyRow) -> some View {
        NavigationLink(value: e) { content }
            .navigationLinkIndicatorVisibility(.hidden)
            .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { store.delete(e.id) } }
    }

    private func line(_ e: Entry, _ s: YearSummary?) -> MoneyRow { MoneyRow(e, summary: s, every: store.every(e)) }
}

extension MoneyRow {
    /// How an entry reads in any list: what counts, and what was paid when that's different.
    init(_ e: Entry, summary: YearSummary?, every: Bill.Every?) {
        var notes: [String] = e.merchant.isEmpty ? [] : [e.category.title]
        if let every { notes.append(every == .month ? "repeats monthly" : "repeats yearly") }
        if e.category.percentMode != .none, let p = e.workPercent, p < 100 { notes.append("\(p)% work") }
        if !e.person.isEmpty { notes.append(e.person) }
        let counts = summary?.counts(e) ?? 0
        let plain = e.category == .unsorted || e.savingID != nil || counts == e.amountCents
        self.init(title: e.title, detail: notes.joined(separator: ", "), cents: plain ? e.amountCents : counts, of: plain ? nil : e.amountCents)
    }
}

/// Only shows when receipts aren't reaching the folder.
struct FolderNotice: View {
    @Environment(Store.self) private var store
    @State private var picking = false

    var body: some View {
        switch store.syncState {
        case .noFolder:
            notice("Receipts are only on this iPhone.", "Pick your iCloud Drive folder")
        case .waiting(let why):
            VStack(alignment: .leading, spacing: 4) {
                Text("Not in your folder yet").foregroundStyle(Theme.ink)
                Text("Everything is safe on this iPhone. Stub tries again each time you open it. \(why)").font(.footnote).foregroundStyle(Theme.mute)
                HStack(spacing: 20) {
                    Button("Try now") { Task { await store.flush() } }
                    Button("Pick the folder again") { picking = true }
                }
                .buttonStyle(.borderless).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .panelRow().folderPicker($picking)
        case .saved, .saving:
            EmptyView()
        }
    }

    private func notice(_ title: String, _ action: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(Theme.ink)
            Button(action) { picking = true }.buttonStyle(.borderless).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        .panelRow().folderPicker($picking)
    }
}
