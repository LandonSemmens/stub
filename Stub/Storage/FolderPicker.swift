import SwiftUI
import UniformTypeIdentifiers

/// Picks the folder, brings back anything already in it, and says what happened.
private struct FolderPicker: ViewModifier {
    @Environment(Store.self) private var store
    @Binding var picking: Bool
    let done: () -> Void
    @State private var working = false

    func body(content: Content) -> some View {
        content
            .disabled(working)
            .overlay { if working { ProgressView() } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                switch result {
                case .failure(let e): store.problem = e.localizedDescription
                case .success(let url): Task { await connect(url) }
                }
            }
    }

    private func connect(_ url: URL) async {
        working = true
        defer { working = false }
        do {
            let back = try await store.connect(url)
            if !CloudFolder.isICloud {
                store.problem = "\(store.folderName) isn’t in iCloud Drive, so receipts there aren’t backed up. In the folder picker, tap Browse, then iCloud Drive."
            } else {
                store.toast = Toast(text: back == 0 ? "Saving to \(store.folderName)" : "\(back) \(back == 1 ? "entry" : "entries") came back")
            }
            done()
        } catch { store.problem = error.localizedDescription }
    }
}

extension View {
    func folderPicker(_ picking: Binding<Bool>, done: @escaping () -> Void = {}) -> some View {
        modifier(FolderPicker(picking: picking, done: done))
    }
}
