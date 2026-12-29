import SwiftUI

/// Settings for the whole app, opened from the gear on every tab.
struct SettingsSheet: View {
    var body: some View { NavigationStack { SettingsView() }.messages() }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("open.camera") private var opensOnCamera = true
    @AppStorage(CameraWorker.autoKey) private var shootsItself = true
    @AppStorage(Scanner.blackAndWhiteKey) private var blackAndWhite = false
    @State private var picking = false
    @State private var saving = false

    private var bills: [Bill] { store.library.bills.filter { !$0.stopped } }
    private var deleted: Int { store.entries.count { $0.deletedAt != nil } }
    private var office: HomeOffice? { store.library.homeOffice[String(Day.today.year)] }

    var body: some View {
        ScrollViewReader { page in
            List {
                HStack {
                    Text("Settings").font(.figure(.largeTitle, .bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(.borderless).font(.figure(.subheadline)).frame(minWidth: 44, minHeight: 44)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                you
                capture
                reminders
                files
                if !bills.isEmpty { billList }
                more.id("more")
            }
            .settingsPage("Settings")
            .toolbarVisibility(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 1).background(Theme.ground) }
            #if DEBUG
            .task { if Samples.name == "settings2" { try? await Task.sleep(for: .seconds(1)); page.scrollTo("more", anchor: .bottom) } }
            #endif
        }
        .folderPicker($picking)
    }

    private var you: some View {
        Section {
            Picker("How you’re paid", selection: library(\.payType)) { ForEach(PayType.allCases) { Text($0.title).tag($0) } }.tint(Theme.mute)
            if store.library.payType.usesScheduleC {
                Picker("Tax rate for estimates", selection: library(\.taxRate)) { ForEach(TaxGuess.rates, id: \.self) { Text("\($0)%").tag($0) } }.tint(Theme.mute)
            }
            NavigationLink { PercentsView() } label: { value("Usual work percents", store.library.percents["phoneInternet"].map { "Phone \($0)%" } ?? "") }
        } header: { Heading("You") } footer: {
            if store.library.payType.usesScheduleC {
                Text("The rate is only for the “less tax” guess. For 2026, 12% covers about $12,400 to $50,400 of taxable income if you’re single, and double that for married couples filing together.")
            }
        }
        .panelRow()
    }

    private var capture: some View {
        Section {
            Toggle("Open on the camera", isOn: $opensOnCamera)
            Toggle("Take the photo by itself", isOn: $shootsItself)
            Picker("Save receipts in", selection: $blackAndWhite) {
                Text("Color").tag(false)
                Text("Black and white").tag(true)
            }
            .tint(Theme.mute)
        } header: { Heading("Capture") }
        .panelRow()
    }

    private var reminders: some View {
        Section {
            Toggle("Missing monthly bills", isOn: library(\.warnsMissingBills))
            Toggle("Same receipt twice", isOn: library(\.warnsDoubles))
            Toggle("Year-end checklist", isOn: library(\.showsYearEnd))
        } header: { Heading("Reminders") } footer: { Text("These show inside Stub, not as phone notifications.") }
        .panelRow()
    }

    private var files: some View {
        Section {
            Button { picking = true } label: { value("Folder", store.folderName.isEmpty ? "Pick a folder" : store.folderName) }
            value("Last saved", lastSaved)
            if !store.folderName.isEmpty {
                Button { Task { saving = true; await store.copyEverything(); saving = false } } label: {
                    HStack { Text("Save everything again").foregroundStyle(Theme.blue); Spacer(); if saving { ProgressView() } }
                }
                .disabled(saving)
                NavigationLink { ShareSetupView() } label: { Text("Set up the share button").foregroundStyle(Theme.blue) }
            }
        } header: { Heading("Your files") } footer: {
            Text(store.folderName.isEmpty && LiveContainer.pickerNeedsFix ? LiveContainer.howToFix : "Open the folder any time in the Files app. On a new iPhone, pick the same folder to bring everything back.")
        }
        .panelRow()
    }

    private var billList: some View {
        Section {
            ForEach(bills) { b in
                NavigationLink { BillView(id: b.id) } label: {
                    value(b.merchant.isEmpty ? b.category.title : b.merchant, "\(Money.text(b.amountCents)) \(b.every == .month ? "monthly" : "yearly")")
                }
            }
        } header: { Heading("Bills that log themselves") }
        .panelRow()
    }

    private var more: some View {
        Section {
            NavigationLink { HomeOfficeView(year: Day.today.year) } label: { value("Home office", office.map { "\($0.feet) sq ft" } ?? "Not set") }
            NavigationLink { HiddenView() } label: { value("Hidden write-offs", String(Set(store.library.hidden.values.joined()).count)) }
            NavigationLink { DeletedView() } label: { value("Recently deleted", String(deleted)) }
            NavigationLink { SourcesView() } label: { Text("Where the rules come from") }
        } header: { Heading("More") } footer: { Text("Limits are for 2026. Stub isn’t tax advice.") }
        .panelRow()
    }

    private var lastSaved: String {
        switch store.syncState {
        case .noFolder: "Only on this iPhone"
        case .waiting: "Waiting for your folder"
        case .saving: "Saving now"
        case .saved:
            store.lastSaved.map { -$0.timeIntervalSinceNow < 60 ? "Just now" : $0.formatted(.relative(presentation: .named)) } ?? "Not yet"
        }
    }

    private func library<V>(_ key: WritableKeyPath<Library, V>) -> Binding<V> {
        Binding { store.library[keyPath: key] } set: { new in store.change { $0[keyPath: key] = new } }
    }

    private func value(_ title: String, _ detail: String) -> some View {
        LabeledContent { Text(detail).foregroundStyle(Theme.mute) } label: { Text(title).foregroundStyle(Theme.ink) }
    }
}

extension View {
    /// Rounded groups on slate, with quiet notes under them.
    func settingsPage(_ title: String) -> some View {
        listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Theme.ground)
            .contentMargins(.top, 8, for: .scrollContent).listSectionSpacing(18)
            .navigationTitle(title).toolbarTitleDisplayMode(.inline)
    }
}

/// The usual work share for each kind of bill that needs one.
private struct PercentsView: View {
    @Environment(Store.self) private var store
    private let kinds = Category.allCases.filter { $0.percentMode != .none }

    var body: some View {
        List {
            Section {
                ForEach(kinds) { c in
                    Picker(c.title, selection: Binding { store.library.percents[c.rawValue] } set: { p in store.change { $0.percents[c.rawValue] = p } }) {
                        Text(c.percentMode == .required ? "Ask me" : "All of it").tag(Int?.none)
                        ForEach(choices(c), id: \.self) { Text("\($0)%").tag(Int?.some($0)) }
                    }
                    .tint(Theme.mute)
                }
            } footer: { Text("Filled in for you on new entries. Entries you already logged stay as they are.") }
            .panelRow()
        }
        .settingsPage("Usual work percents")
    }

    private func choices(_ c: Category) -> [Int] {
        Set(Array(stride(from: 10, through: 100, by: 10)) + [25, 75] + [store.library.percents[c.rawValue]].compactMap { $0 }).sorted()
    }
}

private struct BillView: View {
    let id: UUID
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""

    var body: some View {
        List {
            if let b = store.library.bills.first(where: { $0.id == id }) {
                Section {
                    HStack {
                        Text("Amount")
                        TextField("0.00", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing).accessibilityLabel("Amount")
                    }
                    LabeledContent("Counts as", value: b.category.title)
                    if let p = b.workPercent { LabeledContent("For work", value: "\(p)%") }
                    LabeledContent("Logs itself", value: b.every == .month ? "Every month" : "Every year")
                } footer: { Text("A new amount applies from the next bill on.") }
                .panelRow()
                Section {
                    Button("Stop this bill", role: .destructive) {
                        edit { $0.stopped = true }
                        store.toast = Toast(text: "Stopped") { [store, id] in
                            store.change { l in if let n = l.bills.firstIndex(where: { $0.id == id }) { l.bills[n].stopped = false } }
                        }
                        dismiss()
                    }
                } footer: { Text("What’s already logged stays.") }
                .panelRow()
            }
        }
        .settingsPage(store.library.bills.first { $0.id == id }.map { $0.merchant.isEmpty ? $0.category.title : $0.merchant } ?? "Bill")
        .onAppear { if let b = store.library.bills.first(where: { $0.id == id }) { amount = Money.plain(b.amountCents) } }
        .onDisappear { if let c = Money.parse(amount), c > 0 { edit { $0.amountCents = c } } }
    }

    private func edit(_ change: (inout Bill) -> Void) {
        guard var b = store.library.bills.first(where: { $0.id == id }) else { return }
        let old = b
        change(&b)
        guard b != old else { return }
        store.change { l in if let n = l.bills.firstIndex(where: { $0.id == id }) { l.bills[n] = b } }
    }
}

private struct HiddenView: View {
    @Environment(Store.self) private var store

    var body: some View {
        let ids = Set(store.library.hidden.values.joined())
        List {
            Section {
                ForEach(Finder.all.filter { ids.contains($0.id) }) { f in
                    HStack {
                        TextRow(title: f.title, detail: f.hint)
                        Button("Show") { store.change { l in for y in l.hidden.keys { l.hidden[y]?.removeAll { $0 == f.id } } } }
                            .buttonStyle(.borderless).foregroundStyle(Theme.blue).frame(minWidth: 44, minHeight: 44)
                    }
                }
            } footer: { Text("Write-offs you marked “Not for me”.") }
            .panelRow()
        }
        .settingsPage("Hidden write-offs")
        .overlay { if ids.isEmpty { ContentUnavailableView("Nothing hidden", systemImage: "eye") } }
    }
}

private struct DeletedView: View {
    @Environment(Store.self) private var store

    var body: some View {
        let gone = store.entries.filter { $0.deletedAt != nil }.sorted { $0.deletedAt! > $1.deletedAt! }
        List {
            Section {
                ForEach(gone) { e in
                    HStack {
                        MoneyRow(title: e.title, detail: e.day.spoken, cents: e.paid)
                        Button("Put back") { store.restore(e.id) }.buttonStyle(.borderless).foregroundStyle(Theme.blue).frame(minHeight: 44)
                    }
                }
            } footer: { if !gone.isEmpty { Text("Gone for good after 30 days.") } }
            .panelRow()
        }
        .settingsPage("Recently deleted")
        .overlay { if gone.isEmpty { ContentUnavailableView("Nothing deleted", systemImage: "trash") } }
    }
}

private struct SourcesView: View {
    var body: some View {
        List {
            Section {
                source("Schedule C instructions", "https://www.irs.gov/instructions/i1040sc")
                source("Travel, gifts and meals, Publication 463", "https://www.irs.gov/publications/p463")
                source("Home office, Publication 587", "https://www.irs.gov/publications/p587")
                source("Alabama Department of Revenue", "https://www.revenue.alabama.gov")
            }
            .panelRow()
        }
        .settingsPage("Where the rules come from")
    }

    @ViewBuilder private func source(_ title: String, _ url: String) -> some View {
        if let u = URL(string: url) { Link(title, destination: u).foregroundStyle(Theme.blue) }
    }
}

/// Stub can't add itself to the iPhone's share menu, so a small shortcut does it.
struct ShareSetupView: View {
    private let steps = [
        "Open the Shortcuts app and tap + to make a new shortcut.",
        "Search for the action “Save File” and add it.",
        "On that action, turn off “Ask Where to Save”. Tap the folder and pick Inbox, inside your Stub folder.",
        "Tap the name at the top and rename it “Save to Stub”.",
        "Tap the i button and turn on “Show in Share Sheet”. Then tap Done.",
    ]

    var body: some View {
        List {
            Text("Send emailed receipts and PDFs to Stub from any app. You set this up once.").foregroundStyle(Theme.ink)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            Section {
                ForEach(steps, id: \.self) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\((steps.firstIndex(of: s) ?? 0) + 1)").font(.figure(.subheadline)).foregroundStyle(Theme.blue)
                        Text(s).foregroundStyle(Theme.ink)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let u = URL(string: "shortcuts://") { Link("Open Shortcuts", destination: u).foregroundStyle(Theme.blue) }
            } footer: {
                Text("After that, share a receipt, tap “Save to Stub”, and it’s filed the next time you open Stub. Without the shortcut, choose Save to Files and pick the same Inbox folder.")
            }
            .panelRow()
        }
        .settingsPage("Share button")
    }
}
