import PhotosUI
import SwiftUI

/// The camera, ready when the app opens. Hold still and it files the receipt, or tap.
struct CaptureView: View {
    let active: Bool
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var camera = Camera()
    @State private var typing = false
    @State private var showingSettings = false
    @State private var picked: PhotosPickerItem?
    @State private var reading = false
    @State private var reviewing: Entry?

    private var running: Bool { active && phase == .active && !typing && !showingSettings && picked == nil && reviewing == nil }
    private var ready: Bool {
        #if DEBUG
        if Samples.name == "capture" { return true }
        #endif
        return camera.access == .allowed
    }

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            picture
            if reading {
                ProgressView("Reading the receipt").controlSize(.large)
                    .padding(28).background(Theme.panel, in: .rect(cornerRadius: 16))
            }
        }
        .overlay(alignment: .top) { topBar }
        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
        .task(id: running) {
            guard running else { return camera.stop() }
            camera.worker.onSteady = { Task { await shoot(byItself: true) } }
            await camera.start()
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task { await use(item); picked = nil }
        }
        .fullScreenCover(item: $reviewing) { e in NavigationStack { ReviewView(id: e.id) }.messages() }
        .fullScreenCover(isPresented: $typing) { TypeView().messages() }
        .sheet(isPresented: $showingSettings) { SettingsSheet() }
        #if DEBUG
        .task {
            // iOS can drop a screen that opens in the same moment the app does.
            guard ["review", "type"].contains(Samples.name) else { return }
            try? await Task.sleep(for: .seconds(1))
            if Samples.name == "review", let e = store.live.last(where: { $0.category == .clientMeals }) { reviewing = e }
            if Samples.name == "type" { typing = true }
        }
        #endif
    }

    @ViewBuilder private var picture: some View {
        #if DEBUG
        if Samples.name == "capture" { SampleCamera() } else { liveCamera }
        #else
        liveCamera
        #endif
    }

    @ViewBuilder private var liveCamera: some View {
        switch camera.access {
        case .allowed:
            CameraPreview(worker: camera.worker).ignoresSafeArea().accessibilityLabel("Camera")
        case .denied:
            noCamera("Camera is off for Stub", "Turn it on in the Settings app, or use Type it and Photos below.", settings: true)
        case .missing:
            noCamera("No camera here", "Use Type it or Photos below.", settings: false)
        case .unknown:
            EmptyView()
        }
    }

    private var topBar: some View {
        HStack {
            if camera.hasLight, camera.access == .allowed {
                round(camera.light ? "flashlight.on.fill" : "flashlight.off.fill", camera.light ? "Turn light off" : "Turn light on", on: camera.light) { camera.light.toggle() }
            }
            Spacer()
            round("gearshape", "Settings") { showingSettings = true }
        }
        .padding(.horizontal, 14).padding(.top, 6)
    }

    private func round(_ symbol: String, _ label: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 19)).frame(width: 44, height: 44)
                .foregroundStyle(on ? Theme.onBlue : Theme.ink)
                .background(on ? Theme.blue : Theme.ground.opacity(0.55), in: .circle)
        }
        .buttonStyle(Pressed()).accessibilityLabel(label)
    }

    private var controls: some View {
        HStack {
            Button { typing = true } label: { side("Type it", "circle.grid.3x3.fill") }
            Spacer()
            Button { Task { await shoot() } } label: {
                Circle().fill(.white).frame(width: 60, height: 60).padding(9)
                    .overlay { Circle().stroke(.white.opacity(0.4), lineWidth: 5).padding(2.5) }
                    .overlay { ShutterRing(camera: camera) }
            }
            .buttonStyle(Pressed())
            .disabled(!ready || reading)
            .opacity(ready ? 1 : 0.3)
            .accessibilityLabel("Take photo and save")
            Spacer()
            PhotosPicker(selection: $picked, matching: .images) { side("Photos", "photo") }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 16)
        .background { LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground.opacity(0.85)], startPoint: .top, endPoint: .bottom) }
    }

    private func side(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20))
            Text(title).font(.figure(.footnote))
        }
        .frame(minWidth: 68, minHeight: 52)
        .contentShape(.rect)
    }

    private func noCamera(_ title: String, _ detail: String, settings: Bool) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "camera")
        } description: { Text(detail) } actions: {
            if settings, let url = URL(string: UIApplication.openSettingsURLString) { Link("Open the Settings app", destination: url) }
        }
    }

    private func shoot(byItself: Bool = false) async {
        guard !reading, reviewing == nil else { return }
        reading = true
        defer { reading = false }
        guard let photo = await camera.worker.takePhoto() else {
            store.toast = Toast(text: "The photo didn’t come out. Try again.")
            return
        }
        let scan = await Task.detached { Scanner.scan(photo: photo) }.value
        // Nobody tapped, so only keep it when it reads like a receipt.
        if byItself, scan?.facts.totalCents == nil {
            store.toast = Toast(text: "No total found. Move closer, or tap the button to save it anyway.")
            return
        }
        finish(scan)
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

/// Fills as the receipt holds still. Its own view, so the rest of the screen doesn't redraw with it.
private struct ShutterRing: View {
    let camera: Camera
    private var amount: Double {
        #if DEBUG
        if Samples.name == "capture" { return 0.7 }
        #endif
        return camera.progress
    }

    var body: some View {
        Circle().trim(from: 0, to: amount).stroke(Theme.blue, lineWidth: 5).padding(2.5)
            .rotationEffect(.degrees(-90))
            .animation(.linear(duration: 0.15), value: amount)
            .accessibilityHidden(true)
    }
}
