import SwiftUI

/// Every category, with what belongs in it. Search or scroll.
struct CategoryPicker: View {
    let current: Category?
    let pick: (Category) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private func matches(_ c: Category) -> Bool {
        let s = search.trimmed
        return s.isEmpty || c.title.localizedCaseInsensitiveContains(s) || c.rule.localizedCaseInsensitiveContains(s)
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(Category.Group.allCases) { g in
                    let found = g.categories.filter(matches)
                    if !found.isEmpty {
                        Section {
                            ForEach(found) { c in
                                Button {
                                    dismiss()
                                    pick(c)
                                } label: { row(c) }
                                .slateRow()
                            }
                        } header: { Heading(g.rawValue) }
                    }
                }
            }
            .slateList()
            .overlay { if !Category.allCases.contains(where: { $0.group != nil && matches($0) }) { ContentUnavailableView.search(text: search) } }
            .searchable(text: $search, prompt: "What was it for?")
            .navigationTitle("Category")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationBackground(Theme.ground)
    }

    private func row(_ c: Category) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: c.symbol).foregroundStyle(Theme.mute).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title).foregroundStyle(Theme.ink)
                Text(c.rule).font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute)
            }
            Spacer(minLength: 0)
            if c == current { Image(systemName: "checkmark").foregroundStyle(Theme.blue).accessibilityLabel("Current") }
        }
        .contentShape(.rect)
    }
}
