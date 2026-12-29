import PhotosUI
import SwiftUI

/// The camera, ready when the app opens. One tap files the receipt.
struct CaptureView: View {
    let active: Bool
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var camera = Camera()
    @State private var typing = false
    @State private var picked: PhotosPickerItem?
    @State private var reading = false
    @State private var reviewing: Entry?

    private var running: Bool { active && phase == .active && !typing && reviewing == nil }

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            switch camera.access {
            case .allowed:
                CameraPreview(worker: camera.worker).ignoresSafeArea(edges: .top)
                    .accessibilityLabel("Camera")
            case .denied:
                noCamera("Camera is off for Stub", "Turn it on in Settings, or use Type it and Photos below.", settings: true)
            case .missing:
                noCamera("No camera here", "Use Type it or Photos below.", settings: false)
            case .unknown:
                EmptyView()
            }
            if reading {
                ProgressView("Reading the receipt").controlSize(.large)
                    .padding(28).background(Theme.panel, in: .rect(cornerRadius: 18))
            }
        }
        .overlay(alignment: .topTrailing) {
            if camera.hasLight, camera.access == .allowed {
                Button { camera.light.toggle() } label: {
                    Image(systemName: camera.light ? "flashlight.on.fill" : "flashlight.off.fill")
                        .font(.title3).frame(width: 48, height: 48)
                        .foregroundStyle(camera.light ? Theme.onBlue : Theme.ink)
                        .background(camera.light ? Theme.blue : Theme.ground.opacity(0.75), in: .circle)
                }
                .accessibilityLabel(camera.light ? "Turn light off" : "Turn light on")
                .padding(16)
            }
        }
        .safeAreaInset(edge: .bottom) { controls }
        .task(id: running) { if running { await camera.start() } else { camera.stop() } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task { await use(item) }
        }
        .fullScreenCover(item: $reviewing) { e in NavigationStack { ReviewView(id: e.id) }.messages() }
        .fullScreenCover(isPresented: $typing) { TypeView().messages() }
        #if DEBUG
        .onAppear {
            if Samples.name == "review", let e = store.live.last(where: { $0.category == .clientMeals }) { reviewing = e }
            if Samples.name == "type" { typing = true }
        }
        #endif
    }

    private var controls: some View {
        HStack {
            Button { typing = true } label: { side("Type it", "keyboard") }
            Spacer()
            Button { Task { await shoot() } } label: {
                Circle().fill(.white).frame(width: 62, height: 62)
                    .padding(5).overlay { Circle().strokeBorder(.white, lineWidth: 3) }
            }
            .buttonStyle(Pressed())
            .disabled(camera.access != .allowed || reading)
            .opacity(camera.access == .allowed ? 1 : 0.3)
            .accessibilityLabel("Take photo and save")
            Spacer()
            PhotosPicker(selection: $picked, matching: .images) { side("Photos", "photo") }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 28).padding(.vertical, 14)
        .background(Theme.ground.opacity(0.85))
    }

    private func side(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.title3)
            Text(title).font(.footnote.weight(.medium))
        }
        .frame(minWidth: 68, minHeight: 52)
        .contentShape(.rect)
    }

    private func noCamera(_ title: String, _ detail: String, settings: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "camera")
        } description: { Text(detail) } actions: {
            if settings, let url = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: url)
            }
        }
    }

    private func shoot() async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        guard let photo = await camera.worker.takePhoto() else {
            store.toast = Toast(text: "The photo didn’t come out. Try again.")
            return
        }
        finish(await Task.detached { Scanner.scan(photo: photo) }.value)
    }

    private func use(_ item: PhotosPickerItem) async {
        reading = true
        defer { reading = false }
        let data = try? await item.loadTransferable(type: Data.self)
        finish(await Task.detached { data.flatMap { Scanner.scan(file: $0, name: "photo.jpg") } }.value)
    }

    private func finish(_ scan: Scan?) {
        guard let scan else {
            store.toast = Toast(text: "That picture couldn’t be opened. Try another.")
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        reviewing = store.add(scan)
    }
}
