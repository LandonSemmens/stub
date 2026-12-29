import SwiftUI

/// What you haven't claimed comes first, then what you have.
struct ClaimsView: View {
    @Environment(Store.self) private var store
    @State private var year = Day.today.year
    @State private var showAll = false

    private enum Place: Hashable { case finder(String), category(Category), saving(String), homeOffice, never }

    var body: some View {
        let s = store.summary(year)
        let open = Finder.unclaimed(s, library: store.library)
        NavigationStack {
            List {
                if !open.isEmpty {
                    Section {
                        ForEach(open.prefix(showAll ? .max : 4)) { f in
                            NavigationLink(value: f.target == .homeOffice ? Place.homeOffice : .finder(f.id)) {
                                TextRow(title: f.title, detail: f.hint, symbol: "plus")
                            }
                            .slateRow()
                        }
                        if open.count > 4 {
                            Button(showAll ? "Show fewer" : "Show \(open.count - 4) more") { showAll.toggle() }.foregroundStyle(Theme.blue).slateRow()
                        }
                    } header: { Heading("Not claimed yet") }
                }
                Section {
                    if s.homeOfficeCents > 0 {
                        NavigationLink(value: Place.homeOffice) { MoneyRow(title: "Home office", detail: "Space at home", cents: s.homeOfficeCents) }.slateRow()
                    }
                    ForEach(s.categories.filter { !$0.category.isExcluded }) { t in
                        NavigationLink(value: Place.category(t.category)) {
                            MoneyRow(title: t.category.title, detail: t.entries == 1 ? "1 entry" : "\(t.entries) entries", cents: t.counts, of: t.counts == t.spent ? nil : t.spent)
                        }
                        .slateRow()
                    }
                    if s.total == 0 { Text("Nothing yet. Your first receipt starts the list.").foregroundStyle(Theme.mute).slateRow() }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        Heading("Claimed")
                        Spacer()
                        Text(Money.text(s.total)).font(.figure(.title2, .bold)).monospacedDigit().foregroundStyle(Theme.blue)
                            .accessibilityLabel("Total \(Money.text(s.total))")
                    }
                }
                Section {
                    ForEach(BigSaving.list(for: store.library.payType)) { b in
                        NavigationLink(value: Place.saving(b.id)) { TextRow(title: b.title, detail: b.hint) }.slateRow()
                    }
                } header: { Heading("Bigger savings on your return") }
                Section {
                    ForEach(s.categories.filter { $0.category == .firstLicense || $0.category.group == .never }) { t in
                        NavigationLink(value: Place.category(t.category)) { MoneyRow(title: t.category.title, detail: "Not in your total", cents: t.spent) }.slateRow()
                    }
                    NavigationLink("What never counts", value: Place.never).slateRow()
                } header: { Heading("Left out") }
            }
            .slateList()
            .navigationTitle("\(String(year)) write-offs")
            .toolbar {
                if store.years.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) { YearMenu(year: $year) }
                }
            }
            .navigationDestination(for: Place.self) { p in
                switch p {
                case .finder(let id): if let f = Finder.all.first(where: { $0.id == id }) { FinderDetail(finder: f, year: year) }
                case .category(let c): CategoryEntries(category: c, year: year)
                case .saving(let id): if let b = BigSaving.all.first(where: { $0.id == id }) { SavingDetail(saving: b, year: year) }
                case .homeOffice: HomeOfficeView(year: year)
                case .never: NeverCounts()
                }
            }
            .navigationDestination(for: Entry.self) { ReviewView(id: $0.id, style: .later) }
        }
    }
}

struct YearMenu: View {
    @Environment(Store.self) private var store
    @Binding var year: Int
    var body: some View {
        Menu(String(year)) {
            Picker("Year", selection: $year) { ForEach(store.years, id: \.self) { Text(String($0)).tag($0) } }
        }
    }
}

struct TextRow: View {
    let title: String
    let detail: String
    var symbol: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            if let symbol { Image(systemName: symbol).foregroundStyle(Theme.blue).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.ink)
                Text(detail).font(.footnote).foregroundStyle(Theme.mute)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One missed write-off: what it is, one button to log it, one to hide it.
private struct FinderDetail: View {
    let finder: Finder
    let year: Int
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false

    private var preset: Entry {
        var e = Entry(day: .today)
        if case .category(let c) = finder.target { e.category = c }
        if finder.target == .heldBack { e.heldBack = true }
        return e
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(finder.detail).foregroundStyle(Theme.ink)
                if case .category(let c) = finder.target { Text(c.rule).foregroundStyle(Theme.mute) }
                Button("Log it") { adding = true }.buttonStyle(MainButton())
                Button("Not for me") {
                    store.change { $0.hidden[String(year), default: []].append(finder.id) }
                    store.toast = Toast(text: "\(finder.title) hidden") { [store] in
                        store.change { $0.hidden[String(year)]?.removeAll { $0 == finder.id } }
                    }
                    dismiss()
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(20)
        }
        .background(Theme.ground)
        .navigationTitle(finder.title)
        .toolbarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $adding, onDismiss: { if finder.isClaimed(store.summary(year)) { dismiss() } }) {
            TypeView(preset: preset, title: finder.title).messages()
        }
    }
}

private struct CategoryEntries: View {
    let category: Category
    let year: Int
    @Environment(Store.self) private var store

    var body: some View {
        let s = store.summary(year)
        List {
            Text(category.rule).foregroundStyle(Theme.mute).slateRow()
            ForEach(s.entries.reversed().filter { $0.category == category }) { e in
                NavigationLink(value: e) {
                    let counts = s.counts(e)
                    MoneyRow(title: e.title, detail: [e.day.spoken, e.person].filter { !$0.isEmpty }.joined(separator: ", "),
                             cents: category.isExcluded ? e.amountCents : counts,
                             of: category.isExcluded || counts == e.amountCents ? nil : e.amountCents)
                }
                .slateRow()
                .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { store.delete(e.id) } }
            }
        }
        .slateList()
        .navigationTitle(category.title)
        .toolbarTitleDisplayMode(.inline)
    }
}

struct SavingDetail: View {
    let saving: BigSaving
    let year: Int
    @Environment(Store.self) private var store
    @State private var adding = false

    private var records: [Entry] { store.live.filter { $0.savingID == saving.id && $0.day.year == year }.reversed() }
    private var preset: Entry {
        var e = Entry(day: .today, merchant: saving.title, category: .personalSaving)
        e.savingID = saving.id
        return e
    }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 16) {
                Text(saving.hint).foregroundStyle(Theme.ink)
                rule("Federal", saving.federal)
                rule("Alabama", saving.alabama)
                Text("This isn’t a work expense, so it stays out of your write-off total. Stub keeps the amount and the paper for your return.")
                    .font(.footnote).foregroundStyle(Theme.mute)
            }
            .listRowSeparator(.hidden).slateRow()
            Button("Add an amount", systemImage: "plus") { adding = true }.foregroundStyle(Theme.blue).frame(minHeight: 44).slateRow()
            ForEach(records) { e in
                NavigationLink(value: e) { MoneyRow(title: e.day.spoken, detail: e.receipt == nil ? "No paper yet" : "", cents: e.amountCents) }.slateRow()
            }
        }
        .slateList()
        .navigationTitle(saving.title)
        .toolbarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $adding) { TypeView(preset: preset, title: saving.title).messages() }
    }

    private func rule(_ who: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(who).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mute)
            Text(text).foregroundStyle(Theme.ink)
        }
    }
}

private struct NeverCounts: View {
    private let rows: [(String, String)] = Category.Group.never.categories.filter { $0 != .notBusiness }.map { ($0.title, $0.rule) } + [
        ("Club dues", "Country, golf, social and airline clubs don’t count."),
        ("Commuting", "Home to a regular office doesn’t count. Your mileage app handles the rest."),
        ("Fines", "Parking and speeding tickets don’t count."),
        ("Your own time", "Only money you spend counts."),
    ]

    var body: some View {
        List {
            ForEach(rows, id: \.0) { r in TextRow(title: r.0, detail: r.1).slateRow() }
        }
        .slateList()
        .navigationTitle("What never counts")
        .toolbarTitleDisplayMode(.inline)
    }
}
