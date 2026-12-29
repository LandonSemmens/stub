import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Adds a receipt to an entry that already exists: camera, Photos or a file.
struct AddReceipt: View {
    let title: String
    var symbol = "camera"
    let done: (Scan) -> Void
    @Environment(Store.self) private var store
    @State private var shooting = false
    @State private var choosingPhoto = false
    @State private var choosingFile = false
    @State private var picked: PhotosPickerItem?

    var body: some View {
        Menu {
            Button("Take a photo", systemImage: "camera") { shooting = true }
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            Button("Photos", systemImage: "photo") { choosingPhoto = true }
            Button("Files", systemImage: "folder") { choosingFile = true }
        } label: {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { use(try? await item.loadTransferable(type: Data.self), "photo.jpg") }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.image, .pdf]) { result in
            guard case .success(let url) = result else { return }
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            use(try? Data(contentsOf: url), url.lastPathComponent)
        }
        .fullScreenCover(isPresented: $shooting) {
            PhotoTaker { use($0, "photo.jpg") }.ignoresSafeArea()
        }
    }

    private func use(_ data: Data?, _ name: String) {
        Task {
            let scan = await Task.detached { data.flatMap { Scanner.scan(file: $0, name: name) } }.value
            if let scan { done(scan) } else { store.problem = "That file couldn’t be opened. Try another." }
        }
    }
}

private struct PhotoTaker: UIViewControllerRepresentable {
    let done: (Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: PhotoTaker
        init(_ parent: PhotoTaker) { self.parent = parent }

        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.done((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9))
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { parent.dismiss() }
    }
}
