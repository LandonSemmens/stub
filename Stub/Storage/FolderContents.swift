import Foundation

/// Reads everything Stub keeps in the picked folder, for a new phone or a reinstall.
struct FolderContents: Sendable {
    var entries: [Entry] = []
    var library: Library?
    var files: Set<String> = []

    enum Failure: LocalizedError {
        case unreadable(String)
        var errorDescription: String? {
            switch self {
            case .unreadable(let name):
                "\(name) is in that folder but can’t be read. Nothing was changed. Check your connection, or pick a different folder."
            }
        }
    }

    /// Stops at the first file it can't read, so a file it doesn't understand is never replaced.
    static func load() throws -> FolderContents {
        var out = FolderContents()
        for year in try CloudFolder.list("") where year.count == 4 && Int(year) != nil {
            for name in try CloudFolder.list("\(year)/Data") where name.hasSuffix(".json") {
                let path = "\(year)/Data/\(name)"
                guard let data = try? CloudFolder.read(path), let month = try? JSON.decode([Entry].self, from: data)
                else { throw Failure.unreadable(name) }
                out.entries += month
            }
            for folder in ["Receipts", "Other documents"] {
                for name in try CloudFolder.list("\(year)/\(folder)") { out.files.insert("\(year)/\(folder)/\(name)") }
            }
        }
        if try CloudFolder.list("").contains(FileNames.settings) {
            guard let data = try? CloudFolder.read(FileNames.settings), let lib = try? JSON.decode(Library.self, from: data)
            else { throw Failure.unreadable(FileNames.settings) }
            out.library = lib
        }
        return out
    }
}
