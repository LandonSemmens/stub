import QuickLook
import SwiftUI

/// One entry. Right after a scan it's already saved, so everything here is optional.
/// The Log opens the same screen for later fixes. Changes save themselves.
struct ReviewView: View {
    enum Style { case fresh, later }

    let id: UUID
    var style: Style = .fresh
    /// Closes whatever presented this, when it was pushed inside another screen.
    var close: (() -> Void)?

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Entry?
    @State private var typedAmount = ""
    @State private var editingAmount = false
    @State private var choosing = false
    @State private var preview: URL?
    @State private var gone = false
    @FocusState private var focus: Field?
    private enum Field { case merchant, amount, person, note }

    var body: some View {
        Group {
            if draft != nil {
                content(Binding { draft ?? Entry(day: .today) } set: { draft = $0 })
            } else {
                Color.clear
            }
        }
        .background(Theme.ground)
        .onAppear { if draft == nil { draft = store.entry(id) } }
        .task(id: draft) {
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { commit() }
        }
        .onDisappear(perform: commit)
        .quickLookPreview($preview)
    }

    private func content(_ e: Binding<Entry>) -> some View {
        let entry = e.wrappedValue
        let summary = YearSummary(year: entry.day.year, entries: store.entries.map { $0.id == id ? entry : $0 }, library: store.library)
        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if style == .fresh { savedLine }
                VStack(alignment: .leading, spacing: 2) {
                    TextField("Store or company", text: e.merchant)
                        .font(.figure(.title3)).foregroundStyle(Theme.ink)
                        .focused($focus, equals: .merchant).submitLabel(.done).textInputAutocapitalization(.words)
                        .frame(minHeight: 44)
                    amount(e, counts: summary.counts(entry))
                    explain(entry, counts: summary.counts(entry)).padding(.top, 2)
                }
                if entry.savingID == nil { categories(e) }
                proof(e)
                if entry.category.percentMode != .none { percent(e) }
                details(e)
                receipt(entry)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: focus) { old, now in
            if now == .amount { editingAmount = true } else if old == .amount { editingAmount = false }
        }
        .safeAreaInset(edge: .bottom) {
            if style == .fresh, focus == nil {
                Button(close == nil ? "Next receipt" : "Done", systemImage: close == nil ? "camera" : "checkmark") { leave() }
                    .buttonStyle(MainButton()).padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Theme.ground)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
            if style == .later {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", systemImage: "trash") { remove() }
                }
            }
        }
        .navigationBarBackButtonHidden(style == .fresh)
        .sheet(isPresented: $choosing) { CategoryPicker(current: entry.category) { choose($0, e) } }
    }

    private var savedLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark").accessibilityHidden(true)
            Text(store.syncState == .noFolder ? "Saved on this iPhone" : "Saved to \(CloudFolder.isICloud ? "iCloud Drive" : "your folder")")
            Spacer()
            Button("Undo") { remove() }.fontWeight(.semibold).foregroundStyle(Theme.blue).frame(minWidth: 44, minHeight: 44)
        }
        .font(.subheadline).foregroundStyle(Theme.mute)
    }

    // MARK: Amount

    @ViewBuilder private func amount(_ e: Binding<Entry>, counts: Int) -> some View {
        if editingAmount || e.wrappedValue.amountCents == 0 {
            HStack(spacing: 0) {
                Text("$").foregroundStyle(Theme.mute)
                TextField("0.00", text: $typedAmount)
                    .keyboardType(.decimalPad).focused($focus, equals: .amount)
                    .onChange(of: typedAmount) { _, t in
                        if let c = Money.parse(t) { e.wrappedValue.amountCents = c; e.wrappedValue.tripDays = nil }
                    }
                    .accessibilityLabel("Amount")
                    .task { if editingAmount { focus = .amount } }
            }
            .font(.amount).monospacedDigit().foregroundStyle(Theme.ink).minimumScaleFactor(0.4)
        } else {
            Button {
                typedAmount = Money.plain(e.wrappedValue.amountCents)
                editingAmount = true
            } label: { AmountFigure(cents: e.wrappedValue.amountCents, counts: counts) }
                .buttonStyle(Pressed())
                .accessibilityHint("Changes the amount")
        }
    }

    private func explain(_ e: Entry, counts: Int) -> some View {
        let lead: String = if e.savingID != nil { "Kept for your return." }
            else if e.amountCents == 0 { "Add the amount." }
            else if e.category == .unsorted { "Pick a category." }
            else { "\(Money.text(counts)) counts." }
        let rule = e.category == .unsorted ? "" : e.category.rule
        return Text("\(Text(lead).foregroundStyle(Theme.blue).fontWeight(.semibold)) \(rule)")
            .foregroundStyle(Theme.mute).font(.subheadline)
    }

    // MARK: Category

    private func categories(_ e: Binding<Entry>) -> some View {
        let now = e.wrappedValue.category
        return Wrap {
            if now != .unsorted { Chip(title: now.title, on: true) { choosing = true } }
            ForEach(now.alternatives) { c in Chip(title: c.title) { choose(c, e) } }
            Chip(title: "More") { choosing = true }
        }
    }

    private func choose(_ c: Category, _ e: Binding<Entry>) {
        e.wrappedValue.category = c
        e.wrappedValue.workPercent = c.percentMode == .none ? nil : store.library.percents[c.rawValue]
    }

    // MARK: Who, why, where

    @ViewBuilder private func proof(_ e: Binding<Entry>) -> some View {
        let c = e.wrappedValue.category
        if c.needsPerson {
            ask(c == .gifts ? "Who was it for?" : "Who was it with?", "Name", e.person, .person,
                store.recent(\.person) { $0.category.needsPerson && $0.id != id })
        }
        if c == .clientMeals {
            ask("Why did you meet?", "Reason", e.note, .note, ["New client", "Policy review", "Referral", "Recruiting"])
        }
        if c.needsTrip {
            ask("Where and why did you travel?", "Montgomery, sales meeting", e.note, .note,
                store.recent(\.note) { $0.category.needsTrip && $0.id != id })
        }
        if c == .travelMeals { dailyRate(e) }
    }

    private func ask(_ title: String, _ hint: String, _ text: Binding<String>, _ field: Field, _ answers: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            TextField(hint, text: text)
                .focused($focus, equals: field).submitLabel(.done).textInputAutocapitalization(.sentences)
                .field().accessibilityLabel(title)
            if !answers.isEmpty {
                Wrap { ForEach(answers, id: \.self) { a in Chip(title: a, on: text.wrappedValue == a) { text.wrappedValue = a } } }
            }
        }
    }

    private func dailyRate(_ e: Binding<Entry>) -> some View {
        let rules = TaxRules.forYear(e.wrappedValue.day.year)
        let days = Binding { e.wrappedValue.tripDays ?? 0 } set: { (n: Int) in
            e.wrappedValue.tripDays = n == 0 ? nil : n
            e.wrappedValue.amountCents = rules.dailyMeals(days: n)
        }
        return VStack(alignment: .leading, spacing: 8) {
            Stepper(value: days, in: 0...60) {
                Text(days.wrappedValue == 0 ? "Use the daily rate" : "Daily rate, \(days.wrappedValue) \(days.wrappedValue == 1 ? "day" : "days")")
            }
            Text("Tap + for each day of the trip. It replaces the amount with \(Money.text(rules.mealsDailyRateCents)) a day, and three quarters of that on the first and last day. Some cities have a higher rate. No meal receipts needed.")
                .font(.footnote).foregroundStyle(Theme.mute)
        }
    }

    private func percent(_ e: Binding<Entry>) -> some View {
        let set = e.wrappedValue.workPercent ?? (e.wrappedValue.category.percentMode == .optional ? 100 : nil)
        return VStack(alignment: .leading, spacing: 10) {
            Text("How much is for work?").font(.subheadline.weight(.semibold))
            Wrap {
                ForEach([25, 50, 60, 70, 80, 90, 100], id: \.self) { p in
                    Chip(title: "\(p)%", on: set == p) { e.wrappedValue.workPercent = p }
                }
            }
            if let set {
                Stepper("Exactly \(set)%", value: Binding { set } set: { e.wrappedValue.workPercent = $0 }, in: 1...100)
            }
        }
    }

    // MARK: The rest

    private func details(_ e: Binding<Entry>) -> some View {
        let day = Binding { e.wrappedValue.day.date } set: { (d: Date) in e.wrappedValue.day = Day(d) }
        return VStack(spacing: 0) {
            DatePicker("Date", selection: day, in: ...Date.now, displayedComponents: .date).frame(minHeight: 52)
            if e.wrappedValue.savingID == nil {
                Divider().overlay(Theme.line)
                HStack {
                    Text("Repeats")
                    Spacer()
                    Picker("Repeats", selection: repeats) {
                        Text("Never").tag(Bill.Every?.none)
                        Text("Monthly").tag(Bill.Every?.some(.month))
                        Text("Yearly").tag(Bill.Every?.some(.year))
                    }
                    .labelsHidden()
                }
                .frame(minHeight: 52)
                Divider().overlay(Theme.line)
                Toggle("Held back from my commission", isOn: e.heldBack).frame(minHeight: 52)
            }
            if !e.wrappedValue.category.needsTrip, e.wrappedValue.category != .clientMeals {
                Divider().overlay(Theme.line)
                TextField("Note", text: e.note).focused($focus, equals: .note).submitLabel(.done).frame(minHeight: 52)
            }
        }
        .padding(.horizontal, 16)
        .background(Theme.panel, in: .rect(cornerRadius: 14))
    }

    private var repeats: Binding<Bill.Every?> {
        Binding {
            store.entry(id).flatMap { store.every($0) }
        } set: { every in
            commit()
            store.setRepeats(id, every: every)
        }
    }

    private func receipt(_ e: Entry) -> some View {
        let path = store.entry(id)?.receipt
        return VStack(alignment: .leading, spacing: 12) {
            if let path {
                Button { Task { await open(path) } } label: {
                    Label("Open the receipt", systemImage: "doc.text.image").frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
            }
            AddReceipt(title: path == nil ? "Add a receipt" : "Replace the receipt") { scan in
                commit()
                store.attach(scan, to: id)
                draft = store.entry(id)
            }
        }
    }

    private func open(_ path: String) async {
        guard let url = await store.receiptFile(path) else {
            store.problem = "That receipt isn’t on this iPhone, and your folder can’t be reached right now."
            return
        }
        preview = url
    }

    // MARK: Leaving

    private func commit() {
        guard !gone, let draft else { return }
        store.apply(draft)
    }

    private func leave() {
        commit()
        if let close { close() } else { dismiss() }
    }

    private func remove() {
        commit()
        gone = true
        store.delete(id)
        if let close { close() } else { dismiss() }
    }
}
