import SwiftUI

/// Works out both home office methods and uses the bigger one.
struct HomeOfficeView: View {
    let year: Int
    @Environment(Store.self) private var store
    @State private var feet = ""
    @State private var homeFeet = ""
    @State private var cost = ""
    @State private var months = 12
    @State private var loaded = false

    private var office: HomeOffice {
        HomeOffice(feet: Int(feet) ?? 0, months: months, homeFeet: Int(homeFeet) ?? 0, monthlyCostCents: Money.parse(cost) ?? 0)
    }

    var body: some View {
        let rules = TaxRules.forYear(year)
        let simple = office.simpleCents(rules), actual = office.actualCents()
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Money.text(max(simple, actual))).font(.figure(.largeTitle, .bold)).monospacedDigit()
                        .foregroundStyle(max(simple, actual) > 0 ? Theme.blue : Theme.mute)
                    Text("Only counts for space you use just for this work, regularly, and do most of your admin work in. It can’t be more than your profit.")
                        .font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 12, trailing: 20))
            }
            Section {
                number("Work space, sq ft", $feet)
                Stepper("Months used in \(String(year)): \(months)", value: $months, in: 1...12)
                LabeledContent("Simple way", value: Money.text(simple))
            } footer: { Text("$5 a square foot, up to 300. No bills to save.") }
            .listRowBackground(Theme.panel)
            Section {
                number("Whole home, sq ft", $homeFeet)
                number("Home costs a month", $cost, decimal: true)
                LabeledContent("Share of real costs", value: Money.text(actual))
            } header: { Heading("Try the other way") } footer: {
                Text("Add rent or mortgage interest, power, water, and home or renters insurance. Keep those bills. If you own your home, a preparer can add depreciation. Stub uses whichever way is bigger.")
            }
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Home office")
        .toolbarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear(perform: save)
    }

    private func number(_ title: String, _ text: Binding<String>, decimal: Bool = false) -> some View {
        HStack(spacing: 12) {
            Text(title).layoutPriority(1).accessibilityHidden(true)
            TextField("0", text: text).keyboardType(decimal ? .decimalPad : .numberPad).multilineTextAlignment(.trailing)
                .accessibilityLabel(title)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let o = store.library.homeOffice[String(year)] else { return }
        feet = o.feet > 0 ? String(o.feet) : ""
        homeFeet = o.homeFeet > 0 ? String(o.homeFeet) : ""
        cost = o.monthlyCostCents > 0 ? Money.plain(o.monthlyCostCents) : ""
        months = o.months
    }

    private func save() {
        guard loaded else { return }
        let o = office
        store.change { $0.homeOffice[String(year)] = o.feet == 0 && o.homeFeet == 0 ? nil : o }
    }
}
