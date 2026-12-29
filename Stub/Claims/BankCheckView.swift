import SwiftUI
import UniformTypeIdentifiers

/// Compares a bank statement with the Log and lists purchases that aren't in it.
struct BankCheckView: View {
    @Environment(Store.self) private var store
    @State private var picking = false
    @State private var file: Data?
    @State private var result: BankStatement.Result?
    @State private var showOther = false
    @State private var choosing: BankStatement.Line?

    var body: some View {
        List {
            if let r = result { found(r) } else { intro }
        }
        .slateList()
        .navigationTitle("Check a bank statement")
        .toolbarTitleDisplayMode(.inline)
        .toolbar { if result != nil { ToolbarItem(placement: .topBarTrailing) { Button("New file") { picking = true } } } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { r in
            switch r {
            case .failure(let e): store.problem = e.localizedDescription
            case .success(let url): open(url)
            }
        }
        .sheet(item: $choosing) { l in CategoryPicker(current: l.guess) { add(l, $0) }.messages() }
        #if DEBUG
        .task { if Samples.name == "bank" { file = Samples.statement; refresh() } }
        #endif
    }

    @ViewBuilder private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Find purchases you paid for but never logged.").foregroundStyle(Theme.ink)
            step(1, "On your bank’s website, open the account or card you use for work.")
            step(2, "Choose Download or Export, pick the dates, and choose CSV.")
            step(3, "Open that file here.")
            Button("Open a statement") { picking = true }.buttonStyle(MainButton()).padding(.top, 6)
            Text("The file is read on this iPhone and isn’t saved or sent anywhere. Stub never signs in to your bank.")
                .font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute)
        }
        .quietRow(top: 12)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.figure(.subheadline)).foregroundStyle(Theme.blue)
            Text(text).foregroundStyle(Theme.mute)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func found(_ r: BankStatement.Result) -> some View {
        Text(summary(r)).foregroundStyle(Theme.mute).quietRow(top: 10)
        if r.work.isEmpty, r.meals.isEmpty, r.other.isEmpty {
            Text("Nothing is missing from your Log.").foregroundStyle(Theme.ink).quietRow(top: 16)
        }
        if !r.work.isEmpty {
            Heading("Looks like work").row()
            ForEach(r.work) { row($0) }
        }
        if !r.meals.isEmpty {
            Heading("Meals").row()
            Text("Add only the ones with a client, or on an overnight work trip.").font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute).quietRow()
            ForEach(r.meals) { row($0) }
        }
        if !r.other.isEmpty {
            HStack {
                Heading("Everything else")
                Spacer()
                Button(showOther ? "Hide" : "Show \(r.other.count)") { showOther.toggle() }.buttonStyle(.borderless).foregroundStyle(Theme.blue)
            }
            .quietRow(top: 20)
            if showOther { ForEach(r.other) { row($0) } }
        }
    }

    private func row(_ l: BankStatement.Line) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MoneyRow(title: l.merchant, detail: l.day.spoken + (l.day.year == Day.today.year ? "" : ", \(String(l.day.year))"), cents: l.cents)
            Wrap {
                if let g = l.guess { Chip(title: g.title) { add(l, g) } }
                Chip(title: l.guess == nil ? "Pick a category" : "Other") { choosing = l }
                Chip(title: "Not work") { skip(l) }
            }
            .buttonStyle(.borderless)
        }
        .slateRow()
    }

    private func summary(_ r: BankStatement.Result) -> String {
        let logged = r.alreadyLogged == 0 ? "None of these purchases were in your Log." : "\(r.alreadyLogged) \(r.alreadyLogged == 1 ? "purchase was" : "purchases were") already in your Log."
        guard let d = r.dates else { return logged }
        let f = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "\(d.lowerBound.date.formatted(f)) to \(d.upperBound.date.formatted(f)). \(logged) Tap a category to add one."
    }

    private func open(_ url: URL) {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        do {
            file = try Data(contentsOf: url)
            result = try BankStatement.check(file ?? Data(), entries: store.entries, library: store.library)
        } catch { store.problem = error.localizedDescription }
    }

    private func refresh() {
        guard let file else { return }
        withAnimation(.snappy) { result = try? BankStatement.check(file, entries: store.entries, library: store.library) }
    }

    private func add(_ l: BankStatement.Line, _ c: Category) {
        let e = store.add(Entry(day: l.day, merchant: l.merchant, amountCents: l.cents, category: c))
        store.toast = Toast(text: "Added to \(c.title)") { store.delete(e.id); store.toast = nil; refresh() }
        refresh()
    }

    private func skip(_ l: BankStatement.Line) {
        store.change { $0.dismissed.insert(l.id) }
        store.toast = Toast(text: "Left out") { store.change { $0.dismissed.remove(l.id) }; refresh() }
        refresh()
    }
}
