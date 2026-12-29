import SwiftUI

struct Toast: Identifiable {
    let id = UUID()
    let text: String
    var undo: (() -> Void)?
}

/// Everything the screens show. Changes land on the phone first, then FolderSync copies them.
@MainActor @Observable
final class Store {
    private(set) var entries: [Entry] = []
    private(set) var library = Library()
    private(set) var syncState: SyncState = CloudFolder.isChosen ? .saved : .noFolder
    private(set) var folderName = CloudFolder.displayName
    private(set) var lastSaved = UserDefaults.standard.object(forKey: "saved.at") as? Date
    var toast: Toast?
    var problem: String?

    @ObservationIgnored private let root: URL
    @ObservationIgnored private var sync: FolderSync!
    @ObservationIgnored private var importing = false
    /// Month files on this phone that couldn't be read, to bring back from the folder.
    @ObservationIgnored private var damaged: Set<String> = []

    init(root: URL = .documentsDirectory) {
        self.root = root
        load()
        sync = FolderSync(root: root) { [weak self] state in
            Task { @MainActor in self?.synced(state) }
        }
    }

    private func synced(_ state: SyncState) {
        syncState = state
        guard state == .saved else { return }
        lastSaved = .now
        UserDefaults.standard.set(Date.now, forKey: "saved.at")
    }

    // MARK: Reading

    var live: [Entry] { entries.filter { $0.deletedAt == nil } }
    var years: [Int] { Set(live.map(\.day.year) + [Day.today.year]).sorted(by: >) }
    func entry(_ id: UUID) -> Entry? { entries.first { $0.id == id } }
    func summary(_ year: Int) -> YearSummary { YearSummary(year: year, entries: entries, library: library) }

    /// Names or trips used lately, offered as one-tap answers.
    func recent(_ field: KeyPath<Entry, String>, where match: (Entry) -> Bool, limit: Int = 3) -> [String] {
        var out: [String] = []
        for e in live.reversed() where match(e) && !e[keyPath: field].trimmed.isEmpty {
            let v = e[keyPath: field].trimmed
            if !out.contains(v) { out.append(v) }
            if out.count == limit { break }
        }
        return out
    }

    // MARK: Entries

    /// A scanned receipt becomes a saved entry right away. Corrections come after.
    @discardableResult
    func add(_ scan: Scan) -> Entry {
        var e = Entry(day: scan.facts.day ?? .today, merchant: scan.facts.merchant, amountCents: scan.facts.totalCents ?? 0)
        e.unsure = !scan.facts.sureTotal
        if let last = CategoryGuess.learned(merchant: e.merchant, from: entries) {
            e.category = last.category
            e.workPercent = last.workPercent
        } else if let guess = scan.facts.guess {
            e.category = guess
        }
        return add(e, scan: scan)
    }

    @discardableResult
    func add(_ new: Entry, scan: Scan? = nil) -> Entry {
        var e = new
        fillPercent(&e)
        e.updatedAt = .now
        if let scan {
            e.receipt = keep(scan, for: e)
            keepOriginal(scan, for: e.id)
        }
        entries.append(e)
        sort()
        save(months: [e.day.monthKey], receipts: [e.receipt].compactMap { $0 })
        return e
    }

    /// Another photo of the same receipt. The total is often on the last one.
    func addPage(_ scan: Scan, to id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        var e = entries[i]
        guard let path = keep(scan, for: e, page: e.files.count + 1) else { return }
        e.pages.append(path)
        if let t = scan.facts.totalCents, e.amountCents == 0 || (e.unsure && scan.facts.sureTotal) {
            e.amountCents = t
            e.unsure = !scan.facts.sureTotal
        }
        if e.merchant.isEmpty { e.merchant = scan.facts.merchant }
        e.updatedAt = .now
        entries[i] = e
        save(months: [e.day.monthKey], receipts: [path])
    }

    func markNotDouble(_ id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].notDouble = true
        entries[i].updatedAt = .now
        save(months: [entries[i].day.monthKey])
    }

    /// `isCrop` means it's the same picture cut differently, so the uncropped one still belongs to it.
    func attach(_ scan: Scan, to id: UUID, isCrop: Bool = false) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        var e = entries[i]
        let old = e.receipt
        if let t = scan.facts.totalCents, e.amountCents == 0 || (e.unsure && scan.facts.sureTotal) {
            e.amountCents = t
            e.unsure = !scan.facts.sureTotal
        }
        if e.merchant.isEmpty, e.savingID == nil { e.merchant = scan.facts.merchant }
        if e.category == .unsorted, let g = scan.facts.guess { e.category = g }
        guard let path = keep(scan, for: e) else { return }
        e.receipt = path
        e.updatedAt = .now
        entries[i] = e
        if let old, old != path { discard(old) }
        if !isCrop { try? FileManager.default.removeItem(at: Self.originals.appendingPathComponent("\(id).jpg")) }
        keepOriginal(scan, for: id)
        save(months: [e.day.monthKey], receipts: [path])
    }

    /// Copies the fields a person can edit. The receipt is renamed to match.
    func apply(_ draft: Entry) {
        guard let i = entries.firstIndex(where: { $0.id == draft.id }) else { return }
        let old = entries[i]
        var e = old
        e.day = draft.day
        e.merchant = draft.merchant.trimmed
        e.amountCents = draft.amountCents
        e.paidCents = draft.paidCents
        e.unsure = draft.unsure
        e.category = draft.category
        e.workPercent = draft.workPercent
        e.person = draft.person.trimmed
        e.note = draft.note.trimmed
        e.heldBack = draft.heldBack
        e.tripDays = draft.category == .travelMeals ? draft.tripDays : nil
        fillPercent(&e)
        guard e != old else { return }
        e.updatedAt = .now
        var written: [String] = []
        if let path = old.receipt, let moved = rename(path, for: e) {
            e.receipt = moved
            written = [moved]
        }
        for (n, path) in old.pages.enumerated() {
            guard let moved = rename(path, for: e, page: n + 2) else { continue }
            e.pages[n] = moved
            written.append(moved)
        }
        entries[i] = e
        sort()
        if e.category.percentMode != .none, let p = e.workPercent, library.percents[e.category.rawValue] != p {
            change { $0.percents[e.category.rawValue] = p }
        }
        if let b = e.billID, entries.last(where: { $0.billID == b })?.id == e.id {
            change { lib in
                guard let n = lib.bills.firstIndex(where: { $0.id == b }) else { return }
                lib.bills[n].merchant = e.merchant
                lib.bills[n].amountCents = e.amountCents
                lib.bills[n].category = e.category
                lib.bills[n].workPercent = e.workPercent
                lib.bills[n].note = e.note
            }
        }
        save(months: [old.day.monthKey, e.day.monthKey], receipts: written)
    }

    func delete(_ id: UUID) {
        mark(id, deleted: true)
        toast = Toast(text: "Deleted") { [weak self] in self?.restore(id) }
    }

    func restore(_ id: UUID) { mark(id, deleted: false) }

    private func mark(_ id: UUID, deleted: Bool) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].deletedAt = deleted ? .now : nil
        entries[i].updatedAt = .now
        save(months: [entries[i].day.monthKey])
    }

    // MARK: Settings, bills

    func change(_ edit: (inout Library) -> Void) {
        var l = library
        edit(&l)
        guard l != library else { return }
        l.updatedAt = .now
        library = l
        write((try? JSON.encode(l)) ?? Data(), to: FileNames.settings)
        copy(write: [FileNames.settings] + years.map(writeSpreadsheet))
    }

    func setRepeats(_ id: UUID, every: Bill.Every?) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        let e = entries[i]
        if let old = e.billID { change { l in l.bills.removeAll { $0.id == old } } }
        guard let every else {
            entries[i].billID = nil
            entries[i].updatedAt = .now
            return save(months: [e.day.monthKey])
        }
        var bill = Bill(merchant: e.merchant, amountCents: e.amountCents, category: e.category, start: e.day, loggedThrough: e.day)
        bill.workPercent = e.workPercent
        bill.note = e.note
        bill.every = every
        entries[i].billID = bill.id
        entries[i].updatedAt = .now
        change { $0.bills.append(bill) }
        save(months: [e.day.monthKey])
        logBills()
    }

    func every(_ e: Entry) -> Bill.Every? { library.bills.first { $0.id == e.billID && !$0.stopped }?.every }

    func logBills() {
        for bill in library.bills {
            let due = bill.due(through: .today)
            guard let last = due.last else { continue }
            for d in due { add(bill.entry(on: d)) }
            change { l in
                if let n = l.bills.firstIndex(where: { $0.id == bill.id }) { l.bills[n].loggedThrough = last }
            }
        }
    }

    // MARK: The picked folder

    /// Remembers the folder, brings back anything already in it, then copies the rest up.
    /// Returns how many entries came back.
    func connect(_ url: URL) async throws -> Int {
        let found = try await Task.detached { () throws -> FolderContents in
            try CloudFolder.remember(url)
            do { return try FolderContents.load() } catch {
                CloudFolder.forget()
                throw error
            }
        }.value
        folderName = CloudFolder.displayName
        let before = Set(entries.map(\.id))
        entries = Merge.entries(entries, found.entries)
        if let lib = found.library, lib.updatedAt > library.updatedAt || library.isFresh { library = lib }
        write((try? JSON.encode(library)) ?? Data(), to: FileNames.settings)
        let months = Set(entries.map(\.day.monthKey))
        for m in months { writeMonth(m) }
        let receipts = entries.flatMap(\.files).filter { !found.files.contains($0) }
        copy(write: [FileNames.settings] + months.map { FileNames.data(month: $0) } + receipts + years.map(writeSpreadsheet))
        return entries.filter { !before.contains($0.id) && $0.deletedAt == nil }.count
    }

    /// Runs each time the app comes forward.
    func wake() async {
        await recoverDamaged()
        logBills()
        clearOldDeletions()
        clearOriginals()
        weeklyBackup()
        await sync.flush()
        await importInbox()
    }

    func flush() async { await sync.flush() }

    /// Copies every file on the phone to the folder again.
    func copyEverything() async {
        let paths = [FileNames.settings] + Set(entries.map(\.day.monthKey)).map { FileNames.data(month: $0) } + entries.flatMap(\.files) + years.map(writeSpreadsheet)
        await sync.add(write: paths)
        await sync.flush()
    }

    private func recoverDamaged() async {
        for path in damaged {
            let found = await Task.detached { try? JSON.decode([Entry].self, from: CloudFolder.read(path)) }.value
            guard let found else { continue }
            damaged.remove(path)
            entries = Merge.entries(entries, found)
            save(months: found.map(\.day.monthKey))
        }
    }

    /// Receipts dropped into the Inbox folder from Mail or anywhere else.
    private func importInbox() async {
        guard CloudFolder.isChosen, !importing else { return }
        importing = true
        defer { importing = false }
        let names = (try? await Task.detached { try CloudFolder.list("Inbox") }.value) ?? []
        var added = 0
        for name in names where Scanner.canRead(name) {
            guard let scan = await Task.detached(operation: { () -> Scan? in
                guard let data = try? CloudFolder.read("Inbox/\(name)") else { return nil }
                return Scanner.scan(file: data, name: name)
            }).value else { continue }
            let e = add(scan)
            guard e.receipt != nil else { // Not safely on the phone, so leave it in the Inbox.
                entries.removeAll { $0.id == e.id }
                save(months: [e.day.monthKey])
                break
            }
            added += 1
            try? await Task.detached { try CloudFolder.remove("Inbox/\(name)") }.value
        }
        if added > 0 { toast = Toast(text: added == 1 ? "1 receipt added from your Inbox folder" : "\(added) receipts added from your Inbox folder") }
    }

    /// The receipt on this phone, fetched from the folder first if it isn't here yet.
    func receiptFile(_ path: String) async -> URL? {
        let local = root.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        return await Task.detached {
            guard let data = try? CloudFolder.read(path) else { return nil }
            try? FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: local, options: .atomic)
            return FileManager.default.fileExists(atPath: local.path) ? local : nil
        }.value
    }

    /// Saves the preparer's summary beside the receipts.
    func saveSummary(_ pdf: Data, year: Int) -> Bool {
        guard write(pdf, to: FileNames.summary(year: year)) else { return false }
        copy(write: [FileNames.summary(year: year), writeSpreadsheet(year)])
        return true
    }

    // MARK: Files on the phone

    private func load() {
        let fm = FileManager.default
        var found: [Entry] = []
        for year in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] where year.count == 4 && Int(year) != nil {
            let dir = root.appendingPathComponent("\(year)/Data")
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasSuffix(".json") {
                let url = dir.appendingPathComponent(name)
                do { found += try JSON.decode([Entry].self, from: Data(contentsOf: url)) } catch {
                    // Keep the damaged file so nothing is lost, and say so.
                    try? fm.copyItem(at: url, to: url.appendingPathExtension("unreadable"))
                    damaged.insert("\(year)/Data/\(name)")
                    problem = "\(name) couldn’t be read. A copy was kept. Stub will bring it back from your folder."
                }
            }
        }
        entries = Merge.entries(found, [])
        if let data = try? Data(contentsOf: root.appendingPathComponent(FileNames.settings)),
           let lib = try? JSON.decode(Library.self, from: data) { library = lib }
    }

    private func sort() { entries.sort { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) } }

    private func fillPercent(_ e: inout Entry) {
        if e.category.percentMode == .none { e.workPercent = nil } else if e.workPercent == nil {
            e.workPercent = library.percents[e.category.rawValue]
        }
    }

    private func save(months list: [String], receipts: [String] = []) {
        let months = Set(list)
        for m in months { writeMonth(m) }
        let sheets = Set(months.compactMap { Int($0.prefix(4)) }).map(writeSpreadsheet)
        copy(write: receipts + months.map { FileNames.data(month: $0) } + sheets)
    }

    private func writeMonth(_ m: String) {
        write((try? JSON.encode(entries.filter { $0.day.monthKey == m })) ?? Data(), to: FileNames.data(month: m))
    }

    private func writeSpreadsheet(_ year: Int) -> String {
        let path = FileNames.spreadsheet(year: year)
        write(Spreadsheet.csv(summary(year)), to: path)
        return path
    }

    @discardableResult
    private func write(_ data: Data, to path: String) -> Bool {
        let url = root.appendingPathComponent(path)
        do {
            guard !data.isEmpty else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            problem = "Couldn’t save on this phone: \(error.localizedDescription)"
            return false
        }
    }

    private func copy(write: [String] = [], delete: [String] = []) {
        let s = sync
        Task { await s?.add(write: write, delete: delete) }
    }

    private func keep(_ scan: Scan, for e: Entry, page: Int = 1) -> String? {
        let path = FileNames.receipt(for: e, ext: scan.ext, taken: taken(except: e.id), page: page)
        return write(scan.data, to: path) ? path : nil
    }

    // Uncropped pictures stay a week in the phone's cache, in case a crop needs fixing.
    private static let originals = URL.cachesDirectory.appendingPathComponent("originals")

    private func keepOriginal(_ scan: Scan, for id: UUID) {
        guard let data = scan.original else { return }
        try? FileManager.default.createDirectory(at: Self.originals, withIntermediateDirectories: true)
        try? data.write(to: Self.originals.appendingPathComponent("\(id).jpg"))
    }

    private func clearOriginals() {
        let old = Date.now.addingTimeInterval(-7 * 86_400)
        for u in (try? FileManager.default.contentsOfDirectory(at: Self.originals, includingPropertiesForKeys: [.creationDateKey])) ?? []
        where (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast < old { try? FileManager.default.removeItem(at: u) }
    }

    /// The best picture to crop from: the whole photo if it's still here, or the saved receipt.
    func croppable(_ e: Entry) async -> CGImage? {
        let whole = Self.originals.appendingPathComponent("\(e.id).jpg")
        if FileManager.default.fileExists(atPath: whole.path) { return CGImage.load(whole) }
        guard let path = e.receipt, !path.hasSuffix(".pdf"), let url = await receiptFile(path) else { return nil }
        return CGImage.load(url)
    }

    private func taken(except id: UUID) -> Set<String> { Set(entries.filter { $0.id != id }.flatMap(\.files)) }

    /// Nil when the name already fits, or the file isn't on this phone.
    private func rename(_ path: String, for e: Entry, page: Int = 1) -> String? {
        let new = FileNames.receipt(for: e, ext: (path as NSString).pathExtension, taken: taken(except: e.id), page: page)
        let from = root.appendingPathComponent(path), to = root.appendingPathComponent(new)
        guard new != path, FileManager.default.fileExists(atPath: from.path) else { return nil }
        do {
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
            try FileManager.default.moveItem(at: from, to: to)
        } catch { return nil }
        copy(delete: [path])
        return new
    }

    private func discard(_ path: String) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent(path))
        copy(delete: [path])
    }

    /// Deleted entries stay 30 days, then they and their receipts go.
    private func clearOldDeletions() {
        let cutoff = Date.now.addingTimeInterval(-30 * 86_400)
        let old = entries.filter { ($0.deletedAt ?? .distantFuture) < cutoff }
        guard !old.isEmpty else { return }
        let ids = Set(old.map(\.id))
        entries.removeAll { ids.contains($0.id) }
        old.flatMap(\.files).forEach(discard)
        save(months: old.map(\.day.monthKey))
    }

    private struct Backup: Encodable { let entries: [Entry]; let settings: Library }

    private func weeklyBackup() {
        let key = "backup.last"
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard !entries.isEmpty, last < .now.addingTimeInterval(-7 * 86_400),
              let data = try? JSON.encode(Backup(entries: entries, settings: library)) else { return }
        let path = "Backups/Stub backup \(Day.today).json"
        guard write(data, to: path) else { return }
        UserDefaults.standard.set(Date.now, forKey: key)
        let dir = root.appendingPathComponent("Backups")
        let old = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted().dropLast(8).map { "Backups/\($0)" }
        old.forEach(discard)
        copy(write: [path])
    }

    #if DEBUG
    func loadSamples(_ e: [Entry], _ l: Library) { entries = e; library = l; sort(); syncState = .saved; folderName = "iCloud Drive/Stub"; lastSaved = .now }
    #endif
}
