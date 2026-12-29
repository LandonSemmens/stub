import SwiftUI

/// Shows in December, gone in January.
struct YearEndView: View {
    let year: Int
    @Environment(Store.self) private var store

    var body: some View {
        let done = Set(store.library.yearEndDone[String(year)] ?? [])
        List {
            ForEach(YearEndStep.all) { s in
                let on = done.contains(s.id)
                Button { toggle(s.id, on) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(on ? Theme.blue : Theme.mute)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).foregroundStyle(Theme.ink)
                            Text(s.detail).font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(Pressed()).slateRow()
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Text("Don’t buy something just for the write-off. It gives back only part of the price.")
                .font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute).quietRow(top: 14)
        }
        .slateList()
        .navigationTitle("Before December 31")
        .toolbarTitleDisplayMode(.large)
    }

    private func toggle(_ id: String, _ on: Bool) {
        store.change { l in
            if on { l.yearEndDone[String(year)]?.removeAll { $0 == id } } else { l.yearEndDone[String(year), default: []].append(id) }
        }
    }
}
