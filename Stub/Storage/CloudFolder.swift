import Foundation

/// The iCloud Drive folder picked in setup. iOS lets an app keep using a folder the user picked,
/// through a saved bookmark, with no iCloud entitlement and no paid account.
/// Everything here blocks on file coordination, so call it off the main thread.
enum CloudFolder {
    private static let bookmarkKey = "folder.bookmark"
    private static let pathKey = "folder.path"
    private static let subfolderKey = "folder.sub"

    enum Failure: LocalizedError {
        case noFolder, unreachable
        var errorDescription: String? {
            switch self {
            case .noFolder: "No folder picked yet."
            case .unreachable: "Stub can’t open your folder. Pick it again."
            }
        }
    }

    static var isChosen: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    /// iCloud Drive paths run through Apple's CloudDocs container.
    static var isICloud: Bool { (UserDefaults.standard.string(forKey: pathKey) ?? "").contains("CloudDocs") }

    /// What to call the folder on screen, for example "iCloud Drive/Stub".
    static var displayName: String {
        guard let path = UserDefaults.standard.string(forKey: pathKey) else { return "" }
        let parts = path.components(separatedBy: "com~apple~CloudDocs")
        var name = parts.count > 1 ? "iCloud Drive" + parts[1] : (path as NSString).lastPathComponent
        while name.hasSuffix("/") { name.removeLast() }
        let sub = UserDefaults.standard.string(forKey: subfolderKey) ?? ""
        return sub.isEmpty ? name : name + "/" + sub
    }

    /// Remember the folder the picker returned. A folder that isn't already a Stub folder gets
    /// a "Stub" folder inside it, so files never spill into a folder used for something else.
    static func remember(_ url: URL) throws {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let fm = FileManager.default
        let isOurs = url.lastPathComponent == "Stub"
            || fm.fileExists(atPath: url.appendingPathComponent("settings.json").path)
        let d = UserDefaults.standard
        d.set(data, forKey: bookmarkKey)
        d.set(url.path, forKey: pathKey)
        d.set(isOurs ? "" : "Stub", forKey: subfolderKey)
        try withRoot { root in
            try fm.createDirectory(at: root.appendingPathComponent("Inbox"), withIntermediateDirectories: true)
        }
    }

    static func forget() {
        for k in [bookmarkKey, pathKey, subfolderKey] { UserDefaults.standard.removeObject(forKey: k) }
    }

    /// Opens the folder, runs the work and closes it again.
    static func withRoot<T>(_ work: (URL) throws -> T) throws -> T {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: bookmarkKey) else { throw Failure.noFolder }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        else { throw Failure.unreachable }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            d.set(fresh, forKey: bookmarkKey)
            d.set(url.path, forKey: pathKey)
        }
        guard (try? url.checkResourceIsReachable()) == true else { throw Failure.unreachable }
        let sub = d.string(forKey: subfolderKey) ?? ""
        let root = sub.isEmpty ? url : url.appendingPathComponent(sub, isDirectory: true)
        if !sub.isEmpty { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        return try work(root)
    }

    // MARK: Files, by path inside the folder ("2026/Receipts/…jpg")

    static func write(_ data: Data, to path: String) throws {
        try withRoot { root in
            let dest = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try coordinate(writing: dest, options: .forReplacing) { try data.write(to: $0, options: .atomic) }
        }
    }

    static func remove(_ path: String) throws {
        try withRoot { root in
            let target = root.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: target.path) else { return }
            try coordinate(writing: target, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
        }
    }

    /// Reads a file. If iCloud only has it online, the coordinated read downloads it first.
    static func read(_ path: String) throws -> Data {
        try withRoot { root in
            let source = root.appendingPathComponent(path)
            var coordination: NSError?
            var result: Result<Data, Error> = .failure(Failure.unreachable)
            NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordination) { url in
                result = Result { try Data(contentsOf: url) }
            }
            if let coordination { throw coordination }
            return try result.get()
        }
    }

    /// File names in a subfolder. Files not downloaded yet can show up as ".name.icloud".
    static func list(_ path: String) throws -> [String] {
        try withRoot { root in
            let dir = root.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
            return try FileManager.default.contentsOfDirectory(atPath: dir.path).compactMap { name in
                if name.hasPrefix("."), name.hasSuffix(".icloud") { return String(name.dropFirst().dropLast(7)) }
                return name.hasPrefix(".") ? nil : name
            }.sorted()
        }
    }

    private static func coordinate(writing url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordination) { u in
            do { try body(u) } catch { failure = error }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
    }
}
