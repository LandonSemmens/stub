import SwiftUI
import UniformTypeIdentifiers

/// Picks the folder, brings back anything already in it, and says what happened.
private struct FolderPicker: ViewModifier {
    @Environment(Store.self) private var store
    @Binding var picking: Bool
    let done: () -> Void
    @State private var working = false
    @State private var chosen: URL?
    @State private var open = false

    func body(content: Content) -> some View {
        content
            .disabled(working)
            .overlay { if working { ProgressView() } }
            .sheet(isPresented: $picking, onDismiss: { open = false; useChosen() }) {
                FolderBrowser { url in
                    chosen = url
                    picking = false
                    useChosen()
                }
                .ignoresSafeArea()
                .onAppear { open = true }
            }
    }

    /// Waits until the picker is off the screen, because a message can't show while it's closing.
    /// iOS doesn't promise whether the answer or the closing comes first.
    private func useChosen() {
        guard !open, let url = chosen else { return }
        chosen = nil
        Task { await connect(url) }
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
        } catch {
            store.problem = LiveContainer.pickerNeedsFix ? LiveContainer.howToFix : error.localizedDescription
        }
    }
}

extension View {
    func folderPicker(_ picking: Binding<Bool>, done: @escaping () -> Void = {}) -> some View {
        modifier(FolderPicker(picking: picking, done: done))
    }
}

/// Apple's own folder picker.
struct FolderBrowser: UIViewControllerRepresentable {
    let picked: (URL?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let p = LiveContainer.plainFolderPicker() ?? UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ c: UIDocumentPickerViewController, context: Context) { context.coordinator.picked = picked }
    func makeCoordinator() -> Coordinator { Coordinator(picked) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var picked: (URL?) -> Void
        init(_ picked: @escaping (URL?) -> Void) { self.picked = picked }
        func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { picked(urls.first) }
        func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { picked(nil) }
    }
}

/// LiveContainer runs apps inside itself and changes how the picker is made: every picker asks for
/// files and folders together, and its picker only answers when "Fix File Picker" is on for the app.
enum LiveContainer {
    static let howToFix = "LiveContainer can block folder picking. Close Stub, hold its icon, tap Settings and turn on “Fix File Picker”, not the Legacy one."

    /// True when Stub is in LiveContainer with that setting off.
    static var pickerNeedsFix: Bool {
        #if DEBUG
        if Samples.name == "setup" { return true }
        #endif
        let read = NSSelectorFromString("guestAppInfo"), defaults = UserDefaults.self as AnyObject
        guard defaults.responds(to: read), let info = defaults.perform(read)?.takeUnretainedValue() as? [String: Any] else { return false }
        return (info["fixFilePickerNew"] as? NSNumber)?.boolValue != true
    }

    /// LiveContainer keeps Apple's original under this name. Calling it gives a folders-only picker again.
    static let original = NSSelectorFromString("hook_initForOpeningContentTypes:asCopy:")

    static func plainFolderPicker() -> UIDocumentPickerViewController? {
        typealias Make = @convention(c) (Unmanaged<AnyObject>, Selector, NSArray, ObjCBool) -> Unmanaged<AnyObject>?
        let type: AnyClass = UIDocumentPickerViewController.self
        guard UIDocumentPickerViewController.instancesRespond(to: original),
              let code = class_getMethodImplementation(type, original),
              let blank = (type as AnyObject).perform(NSSelectorFromString("alloc")) else { return nil }
        let make = unsafeBitCast(code, to: Make.self)
        return make(blank, original, [UTType.folder] as NSArray, false)?.takeRetainedValue() as? UIDocumentPickerViewController
    }
}
