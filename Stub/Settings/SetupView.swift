import SwiftUI

/// Two questions, both skippable, then the camera.
struct SetupView: View {
    let done: () -> Void
    @Environment(Store.self) private var store
    @State private var picking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text("Photograph a receipt.\nStub files it for taxes.")
                    .font(.figure(.title, .bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 10) {
                    Heading("How are you paid for insurance sales?")
                    ForEach(PayType.allCases) { p in option(p) }
                    Text("Not sure? Leave it on 1099. You can change it later in Settings.").font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Heading("Where should receipts go?")
                    Text("Pick iCloud Drive, or a folder in it. Stub makes its own folder there, and you can open it in the Files app.")
                        .font(.figure(.subheadline, .regular)).foregroundStyle(Theme.mute)
                }
            }
            .padding(20).padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.ground)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                if LiveContainer.pickerNeedsFix {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.amber).accessibilityHidden(true)
                        Text(LiveContainer.howToFix).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                    }
                    .font(.figure(.footnote, .regular)).padding(.vertical, 12)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                Button("Pick a folder", systemImage: "folder") { picking = true }.buttonStyle(MainButton())
                Button("Skip for now", action: done).frame(minHeight: 44)
            }
            .padding(.horizontal, 20).padding(.bottom, 4).background(Theme.ground)
        }
        .folderPicker($picking, done: done)
    }

    private func option(_ p: PayType) -> some View {
        let on = store.library.payType == p
        return Button { store.change { $0.payType = p } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.blue : Theme.mute).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.title).font(.figure(.headline)).foregroundStyle(Theme.ink)
                    Text(p.detail).font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(14).background(Theme.panel, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(Pressed())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
