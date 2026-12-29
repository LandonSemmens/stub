import Foundation

enum SyncState: Equatable {
    case noFolder, saved, saving
    case waiting(String)
}

/// Copies files from the phone to the picked folder. Every file is already safe on the phone
/// before it gets here; anything that fails stays on the list and is tried again.
actor FolderSync {
    private enum Op: String, Codable { case write, delete }

    private let root: URL
    private let listURL: URL
    private var pending: [String: Op] = [:]
    private var scheduled: Task<Void, Never>?
    private var running = false
    private let report: @Sendable (SyncState) -> Void

    init(root: URL, report: @escaping @Sendable (SyncState) -> Void) {
        self.root = root
        self.report = report
        let support = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        listURL = support.appendingPathComponent("pending.json")
        if let data = try? Data(contentsOf: listURL), let saved = try? JSONDecoder().decode([String: Op].self, from: data) {
            pending = saved
        }
    }

    func add(write: [String] = [], delete: [String] = []) {
        for p in delete { pending[p] = .delete }
        for p in write { pending[p] = .write }
        remember()
        scheduled?.cancel()
        scheduled = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { flush() }
        }
    }

    /// Copies everything on the list now. New files go first, so a rename never leaves a gap.
    func flush() {
        guard CloudFolder.isChosen else { return report(.noFolder) }
        guard !running else { return }
        guard !pending.isEmpty else { return report(.saved) }
        running = true
        defer { running = false }
        report(.saving)
        var problem: String?
        for (path, op) in pending.sorted(by: { ($0.value == .write ? 0 : 1, $0.key) < ($1.value == .write ? 0 : 1, $1.key) }) {
            do {
                switch op {
                case .write:
                    let local = root.appendingPathComponent(path)
                    if FileManager.default.fileExists(atPath: local.path) {
                        try CloudFolder.write(Data(contentsOf: local), to: path)
                    }
                case .delete:
                    try CloudFolder.remove(path)
                }
                pending[path] = nil
            } catch {
                problem = error.localizedDescription
                if error is CloudFolder.Failure { break }
            }
        }
        remember()
        report(problem.map { .waiting($0) } ?? .saved)
    }

    private func remember() { try? JSONEncoder().encode(pending).write(to: listURL, options: .atomic) }
}
