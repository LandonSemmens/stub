import SwiftUI

struct SettingsButton: View {
    @State private var showing = false
    var body: some View {
        Button("Settings", systemImage: "gearshape") { showing = true }
            .sheet(isPresented: $showing) { NavigationStack { SettingsView() }.messages() }
    }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("open.camera") private var opensOnCamera = true
    @State private var picking = false

    private var deleted: [Entry] { store.entries.filter { $0.deletedAt != nil }.sorted { $0.deletedAt! > $1.deletedAt! } }
    private var bills: [Bill] { store.library.bills.filter { !$0.stopped } }

    var body: some View {
        List {
            Section {
                Picker("How you’re paid", selection: Binding { store.library.payType } set: { p in store.change { $0.payType = p } }) {
                    ForEach(PayType.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Open on the camera", isOn: $opensOnCamera)
            } footer: { Text(store.library.payType.detail) }
            .panelRow()
            Section {
                LabeledContent("Folder", value: store.folderName.isEmpty ? "None" : store.folderName)
                Button(store.folderName.isEmpty ? "Pick a folder" : "Change the folder") { picking = true }.foregroundStyle(Theme.blue)
            } header: { Heading("Where receipts go") } footer: {
                Text("Open it any time in the Files app. Put emailed receipts in its Inbox folder and Stub files them the next time it opens. On a new iPhone, pick the same folder to bring everything back.")
            }
            .panelRow()
            if !bills.isEmpty {
                Section {
                    ForEach(bills) { b in
                        MoneyRow(title: b.merchant.isEmpty ? b.category.title : b.merchant, detail: b.every == .month ? "Monthly" : "Yearly", cents: b.amountCents)
                            .swipeActions { Button("Stop", role: .destructive) { stop(b.id, true) } }
                            .accessibilityAction(named: "Stop") { stop(b.id, true) }
                    }
                } header: { Heading("Bills that log themselves") } footer: { Text("Swipe left to stop one. What’s already logged stays.") }
                .panelRow()
            }
            if !deleted.isEmpty {
                Section {
                    ForEach(deleted) { e in
                        HStack {
                            MoneyRow(title: e.title, detail: e.day.spoken, cents: e.amountCents)
                            Button("Put back") { store.restore(e.id) }.buttonStyle(.borderless).frame(minHeight: 44)
                        }
                    }
                } header: { Heading("Recently deleted") } footer: { Text("Gone for good after 30 days.") }
                .panelRow()
            }
            if !store.library.hidden.isEmpty {
                Section { Button("Show hidden write-offs again") { store.change { $0.hidden = [:] } }.foregroundStyle(Theme.blue) }.panelRow()
            }
            Section {
                source("2026 Schedule C instructions", "https://www.irs.gov/instructions/i1040sc")
                source("Travel, gifts and meals, Publication 463", "https://www.irs.gov/publications/p463")
                source("Home office, Publication 587", "https://www.irs.gov/publications/p587")
                source("Alabama Department of Revenue", "https://www.revenue.alabama.gov")
            } header: { Heading("Where the rules come from") } footer: { Text("Limits are for 2026. Stub isn’t tax advice.") }
            .panelRow()
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .folderPicker($picking)
        .navigationTitle("Settings")
        .toolbarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }

    private func stop(_ id: UUID, _ stopped: Bool) {
        store.change { l in if let n = l.bills.firstIndex(where: { $0.id == id }) { l.bills[n].stopped = stopped } }
    }

    @ViewBuilder private func source(_ title: String, _ url: String) -> some View {
        if let u = URL(string: url) { Link(title, destination: u).foregroundStyle(Theme.blue) }
    }
}
