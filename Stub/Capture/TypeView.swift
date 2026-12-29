import SwiftUI

/// No receipt: type the amount, tap the category, done.
struct TypeView: View {
    /// Starts from an entry that already knows its category, for "Not claimed yet" and bigger savings.
    var preset: Entry?
    var title = "Type it"
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var choosing = false
    @State private var reviewing: Entry?

    private var cents: Int { Money.parse(typed) ?? 0 }
    private var known: Category? { preset.flatMap { $0.category == .unsorted ? nil : $0.category } }
    private var choices: [Category] {
        preset?.heldBack == true ? [.eo, .leads, .software, .licenses, .bankFees] : CategoryGuess.favorites(from: store.entries)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text(typed.isEmpty ? "$0" : "$" + typed)
                    .font(.amount).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
                    .foregroundStyle(typed.isEmpty ? Theme.mute.opacity(0.6) : Theme.ink)
                    .accessibilityLabel("Amount, \(Money.text(cents))")
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if let known {
                            Text(known.rule).font(.figure(.subheadline, .regular)).foregroundStyle(Theme.mute)
                        } else {
                            Heading(cents == 0 ? "Type the amount" : "Tap one to save")
                            Wrap {
                                ForEach(choices) { c in Chip(title: c.title) { save(c) } }
                                Chip(title: "More") { choosing = true }
                            }
                            .disabled(cents == 0)
                            .opacity(cents == 0 ? 0.4 : 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                Keypad(text: $typed)
                if let known {
                    Button("Save") { save(known) }.buttonStyle(MainButton()).disabled(cents == 0)
                }
            }
            .padding(20)
            .background(Theme.ground)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .sheet(isPresented: $choosing) { CategoryPicker(current: nil) { save($0) } }
            .navigationDestination(item: $reviewing) { e in ReviewView(id: e.id, close: { dismiss() }) }
        }
        #if DEBUG
        .onAppear { if Samples.name == "type" { typed = "18" } }
        #endif
    }

    /// Saved with one tap. The next screen opens only when the category needs a name, trip or percent.
    private func save(_ c: Category) {
        guard cents > 0 else { return }
        var new = Entry(day: .today, amountCents: cents, category: c)
        new.heldBack = preset?.heldBack ?? false
        new.savingID = preset?.savingID
        new.merchant = preset?.merchant ?? ""
        let e = store.add(new)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if preset != nil || c.needsPerson || c.needsTrip || (c.percentMode == .required && e.workPercent == nil) {
            reviewing = e
        } else {
            store.toast = Toast(text: "\(Money.text(e.amountCents)) saved to \(c.title)") { [store] in store.delete(e.id) }
            dismiss()
        }
    }
}

struct Keypad: View {
    @Binding var text: String
    private let keys = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [".", "0", "⌫"]]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(keys, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { k in
                        Button { press(k) } label: {
                            Group {
                                if k == "⌫" { Image(systemName: "delete.left") } else { Text(k) }
                            }
                            .font(.figure(.title2, .medium))
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Theme.panel, in: .rect(cornerRadius: 12))
                            .contentShape(.rect)
                        }
                        .buttonStyle(Pressed())
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel(k == "⌫" ? "Delete" : k == "." ? "Decimal point" : k)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: text)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func press(_ k: String) {
        if k == "⌫" { text = String(text.dropLast()); return }
        var next = text + k
        if k == ".", text.isEmpty { next = "0." }
        if text == "0", k != "." { next = k }
        if Money.parse(next) != nil { text = next }
    }
}
