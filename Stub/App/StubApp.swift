import SwiftUI

@main
struct StubApp: App {
    @State private var store: Store

    init() {
        Self.styleBars()
        #if DEBUG
        _store = State(initialValue: Samples.requested ? Samples.store() : Store())
        #else
        _store = State(initialValue: Store())
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.blue)
        }
    }

    /// Titles in Public Sans.
    private static func styleBars() {
        let ink = UIColor(Theme.ink)
        if let f = UIFont(name: "PublicSans-SemiBold", size: 17) {
            UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: f, maximumPointSize: 24), .foregroundColor: ink]
        }
        if let f = UIFont(name: "PublicSans-Bold", size: 30) {
            UINavigationBar.appearance().largeTitleTextAttributes = [
                .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: f, maximumPointSize: 44), .foregroundColor: ink]
        }
    }
}

enum Screen: String, Hashable { case capture, log, claims, taxTime }

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @AppStorage("setup.done") private var setupDone = false
    @State private var keyboardUp = false
    @State private var opened: Set<Screen> = []
    @State private var screen: Screen = UserDefaults.standard.object(forKey: "open.camera") as? Bool ?? true ? .capture : .log

    var body: some View {
        Group {
            #if DEBUG
            if Samples.isAlone { Samples.alone(store) } else if setupDone || Samples.requested { tabs } else { SetupView { setupDone = true } }
            #else
            if setupDone { tabs } else { SetupView { setupDone = true } }
            #endif
        }
        .messages()
        .onChange(of: phase, initial: true) { _, now in
            #if DEBUG
            if Samples.requested { return }
            #endif
            guard setupDone else { return }
            if now == .active { Task { await store.wake() } }
            if now == .background { finishSaving() }
        }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            ZStack {
                page(.capture) { CaptureView(active: screen == .capture) }
                page(.log) { LogView() }
                page(.claims) { ClaimsView() }
                page(.taxTime) { TaxTimeView() }
            }
            if !keyboardUp { TabBar(screen: $screen) }
        }
        .background(Theme.ground)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        #if DEBUG
        .onAppear { if let s = Samples.tab { screen = s } }
        #endif
    }

    /// Made the first time it's opened, then kept, so each tab stays where you left it.
    @ViewBuilder private func page<Content: View>(_ s: Screen, @ViewBuilder _ content: () -> Content) -> some View {
        if screen == s || opened.contains(s) {
            content().opacity(screen == s ? 1 : 0).allowsHitTesting(screen == s).accessibilityHidden(screen != s)
                .onAppear { opened.insert(s) }
        }
    }

    /// Asks iOS for a little time so the last receipt reaches the folder.
    private func finishSaving() {
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask { app.endBackgroundTask(id); id = .invalid }
        Task {
            await store.flush()
            if id != .invalid { app.endBackgroundTask(id); id = .invalid }
        }
    }
}

/// Problems as an alert, and short notes at the bottom with Undo when there is something to undo.
private struct Messages: ViewModifier {
    @Environment(Store.self) private var store

    func body(content: Content) -> some View {
        content.font(.base).tint(Theme.blue).overlay(alignment: .bottom) {
            if let t = store.toast {
                HStack(spacing: 16) {
                    Text(t.text).font(.figure(.subheadline, .regular)).foregroundStyle(Theme.ink)
                    if let undo = t.undo {
                        Button("Undo") { undo(); store.toast = nil }
                            .font(.figure(.subheadline, .semibold)).foregroundStyle(Theme.blue)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, t.undo == nil ? 14 : 4)
                .background(Theme.raised, in: .rect(cornerRadius: 16))
                .padding(.horizontal, 20).padding(.bottom, 76)
                .transition(.opacity)
                .task(id: t.id) {
                    AccessibilityNotification.Announcement(t.text).post()
                    try? await Task.sleep(for: .seconds(t.undo == nil ? 3 : 6))
                    if !Task.isCancelled, store.toast?.id == t.id { store.toast = nil }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast?.id)
        .alert("Something needs a look", isPresented: Binding { store.problem != nil } set: { if !$0 { store.problem = nil } }) {
            Button("OK") {}
        } message: { Text(store.problem ?? "") }
    }
}

extension View {
    /// Sheets and covers need their own, because the ones underneath can't show over them.
    func messages() -> some View { modifier(Messages()) }
}
