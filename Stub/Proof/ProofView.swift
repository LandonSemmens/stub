import SwiftUI
import UniformTypeIdentifiers

/// The first build: proves a picked iCloud Drive folder keeps working after the app is closed.
struct ProofView: View {
    private struct Line: Identifiable { let id = UUID(); let ok: Bool; let text: String }

    @State private var picking = false
    @State private var shooting = false
    @State private var lines: [Line] = []
    @State private var folder = CloudFolder.displayName
    private let runs = "proof.runs"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("1. Pick a folder in iCloud Drive", systemImage: "folder") { picking = true }
                    Button("2. Take a photo and save it", systemImage: "camera") { shooting = true }
                        .disabled(folder.isEmpty)
                    Label("3. Close the app fully, then open it again", systemImage: "arrow.clockwise")
                } footer: {
                    Text(folder.isEmpty ? "No folder picked yet." : "Saving to \(folder)")
                }
                if !lines.isEmpty {
                    Section("Results") {
                        ForEach(lines) { l in
                            Label(l.text, systemImage: l.ok ? "checkmark.circle" : "xmark.octagon")
                                .foregroundStyle(l.ok ? Color.primary : Color.red)
                        }
                    }
                }
            }
            .navigationTitle("Folder test")
        }
        .tint(Color(red: 0x5A / 255, green: 0xA5 / 255, blue: 1))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            Task { await picked(result) }
        }
        .fullScreenCover(isPresented: $shooting) {
            ProofCamera { image in Task { await save(image) } }.ignoresSafeArea()
        }
        .task { await reopened() }
    }

    private func report(_ ok: Bool, _ text: String) { lines.insert(Line(ok: ok, text: text), at: 0) }

    private func attempt(_ good: String, _ work: @escaping @Sendable () throws -> Void) async {
        do {
            try await Task.detached(operation: work).value
            report(true, good)
        } catch { report(false, error.localizedDescription) }
    }

    private func picked(_ result: Result<URL, Error>) async {
        switch result {
        case .failure(let e): report(false, e.localizedDescription)
        case .success(let url):
            await attempt("Folder works") {
                try CloudFolder.remember(url)
                try CloudFolder.write(Data("Stub can write here.".utf8), to: "Test/first write.txt")
                _ = try CloudFolder.read("Test/first write.txt")
            }
            folder = CloudFolder.displayName
            if !CloudFolder.isICloud { report(false, "That folder isn’t in iCloud Drive: \(folder)") }
        }
    }

    private func save(_ image: UIImage) async {
        guard let data = image.jpegData(compressionQuality: 0.6) else { return report(false, "No photo") }
        let name = "photo \(Int(Date.now.timeIntervalSince1970)).jpg"
        await attempt("Photo saved: \(name)") { try CloudFolder.write(data, to: "Test/\(name)") }
    }

    /// The part that matters: writing again after a fresh launch, with no picker.
    private func reopened() async {
        guard CloudFolder.isChosen, lines.isEmpty else { return }
        let n = UserDefaults.standard.integer(forKey: runs) + 1
        UserDefaults.standard.set(n, forKey: runs)
        await attempt("Opened again (time \(n)) and still able to save") {
            try CloudFolder.write(Data("Reopened \(n)".utf8), to: "Test/reopened \(n).txt")
            _ = try CloudFolder.read("Test/first write.txt")
        }
    }
}

private struct ProofCamera: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) { c.sourceType = .camera }
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ProofCamera
        init(_ parent: ProofCamera) { self.parent = parent }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { parent.dismiss() }
    }
}
