import Foundation

// MARK: - Read later: a clean copy of an article
//
// Since 0.11. Safari Reader, Instapaper and Matter all do the same two things:
// find the part of the page that is the article, and keep only its words —
// headings, paragraphs, lists and quotes. Menus, ads, share buttons and
// comments stay behind. Everything here is pure functions over the HTML, so it
// is tested without the network.

/// One piece of an article: a heading, a paragraph, a list item or a quote.
public struct ReadBlock: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case heading, paragraph, item, quote }
    public var kind: Kind
    public var text: String
    /// Headings: 1–6. Not used by the others.
    public var level: Int?
    /// Numbered list items: their number. Bulleted items have none.
    public var number: Int?

    public init(_ kind: Kind, _ text: String, level: Int? = nil, number: Int? = nil) {
        self.kind = kind; self.text = text; self.level = level; self.number = number
    }
}

/// The offline copy of one article: its own small file beside the list, the
/// way transcripts are kept — never inside the shared library file.
public struct ReadingCopy: Codable, Equatable, Sendable {
    public var id: String
    public var url: String
    public var blocks: [ReadBlock]
    public var fetchedAt: Date
    /// 0.12: the words, counted once when the copy is made, so the reading
    /// time never needs the whole text counted again. Copies made by 0.11 have
    /// none (they are counted once, later); 0.11 ignores the field.
    public var wordCount: Int?

    public init(id: String, url: String, blocks: [ReadBlock], fetchedAt: Date = Date(), wordCount: Int? = nil) {
        self.id = id; self.url = url; self.blocks = blocks; self.fetchedAt = fetchedAt
        self.wordCount = wordCount ?? ReadingCopy.count(blocks)
    }

    static func count(_ blocks: [ReadBlock]) -> Int { blocks.reduce(0) { $0 + Readability.words($1.text) } }

    public var words: Int { wordCount ?? ReadingCopy.count(blocks) }

    /// Two devices made a copy of the same card at once and iCloud kept both:
    /// the one with the most words stays (a teaser or a cookie wall is
    /// shorter); with as many words, the newer one.
    public static func best(_ all: [ReadingCopy]) -> ReadingCopy? {
        all.filter { !$0.blocks.isEmpty }.max { a, b in
            a.words != b.words ? a.words < b.words : a.fetchedAt < b.fetchedAt
        }
    }

    /// The reading time (0.12): words ÷ 220, rounded up, never under one.
    public var minutes: Int { ReadTime.minutes(words: words) }

    // THE measure of a place in the text (0.11 review, finding 1): a share of
    // the letters — where the top block starts, plus how far down that block
    // the top of the screen is. The same number lands on the same words on the
    // iPhone and on the Mac, whose lines are much longer; the saved place, the
    // way back to it, a mark's "at 40 %" and a jump to a mark all use it.

    public var measure: TextMeasure { TextMeasure(self) }
    /// Each block's share of all the letters (adds up to 1).
    public var shares: [Double] { measure.shares }
    /// Where each block starts, as a share of all the letters (0 … 1).
    public var starts: [Double] { measure.starts }
    /// The block to show at the top for a place (0 … 1).
    public func block(at position: Double) -> Int { measure.block(at: position) }
    /// The place with block `i` at the top of the screen, `fraction` of it above the top.
    public func place(block i: Int, fraction: Double) -> Double { measure.place(block: i, fraction: fraction) }
    /// How far into its block a place is (0 … 1).
    public func fraction(at position: Double) -> Double { measure.fraction(at: position) }
}

/// The letters of one copy, counted once (a scroll asks many times a second).
public struct TextMeasure: Equatable, Sendable {
    public let starts: [Double]
    public let shares: [Double]

    public init(_ copy: ReadingCopy) {
        let lengths = copy.blocks.map { Double(max(1, $0.text.count)) }
        let total = max(1, lengths.reduce(0, +))
        shares = lengths.map { $0 / total }
        var out: [Double] = []
        var run = 0.0
        for s in shares { out.append(run); run += s }
        starts = out
    }

    public func block(at position: Double) -> Int {
        guard !starts.isEmpty else { return 0 }
        let p = min(max(position, 0), 1)
        return starts.lastIndex(where: { $0 <= p + 0.000_1 }) ?? 0
    }

    public func place(block i: Int, fraction: Double) -> Double {
        guard !starts.isEmpty else { return 0 }
        let k = min(max(i, 0), starts.count - 1)
        return min(max(starts[k] + shares[k] * min(max(fraction, 0), 1), 0), 1)
    }

    public func fraction(at position: Double) -> Double {
        let i = block(at: position)
        guard i < shares.count, shares[i] > 0 else { return 0 }
        return min(max((min(max(position, 0), 1) - starts[i]) / shares[i], 0), 1)
    }
}

/// How far he has read one article (0 … 1), in its own tiny file so scrolling
/// never touches the shared list. `savedAt` is when he was last there — of two
/// devices, the later place wins.
public struct ReadingPosition: Codable, Equatable, Sendable {
    public var at: Double
    public var savedAt: Date
    public init(at: Double, savedAt: Date = Date()) { self.at = at; self.savedAt = savedAt }

    /// Two devices wrote at once: the later place wins.
    public static func merged(_ all: [ReadingPosition]) -> ReadingPosition? {
        all.max { $0.savedAt < $1.savedAt }
    }
}

public extension Mark {
    /// "at 40 %" — where a mark made while reading was made.
    var positionLabel: String? {
        guard let a = at else { return nil }
        return "at \(Int((min(max(a, 0), 1) * 100).rounded())) %"
    }
}

/// Where a file in iCloud Drive is: on this device, still only in iCloud, or nowhere.
public enum CloudState: Equatable, Sendable { case here, inCloud, none }

/// The offline copies, reading positions and mark places, one file each, by
/// card id: `<id>.json`, `<id>.pos.json`, `<id>.marks.json`. Every read and
/// write goes through a file coordinator, as the list itself does.
public struct ReadingShelf: Sendable {
    public let folder: URL
    public init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func copyURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }
    func posURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).pos.json") }
    func marksURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).marks.json") }
    func spareURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).prev.json") }

    // MARK: Coordinated files

    private func load(_ url: URL) -> Data? {
        var out: Data?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in out = try? Data(contentsOf: u) }
        return out
    }

    /// Every write and every conflict settling runs here, one after another —
    /// the app hands its writes to this queue too, so a settling can never put
    /// an older place over a newer one waiting in line (0.11 review round 3).
    public static let queue: DispatchQueue = {
        let q = DispatchQueue(label: "watchlater.reading-files", qos: .utility)
        q.setSpecific(key: queueKey, value: true)
        return q
    }()
    private static let queueKey = DispatchSpecificKey<Bool>()

    /// Runs `work` on the queue (straight away when already on it).
    private func onQueue<R>(_ work: () -> R) -> R {
        DispatchQueue.getSpecific(key: ReadingShelf.queueKey) == true ? work() : ReadingShelf.queue.sync(execute: work)
    }

    /// Merges into a small file: `make` sees what is on file and returns what
    /// to write (nil: leave it). A file only in iCloud is downloaded first
    /// (at most `wait` seconds); if it is still not here nothing is written and
    /// the answer is false — the caller keeps it for later. Never replaces a
    /// file it could not read.
    @discardableResult
    private func merge(_ url: URL, wait: Double, _ make: @escaping (Data?) -> Data?) -> Bool {
        onQueue {
            if CloudFile.state(url) == .inCloud, !CloudFile.downloadBlocking(url, seconds: wait) { return false }
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &err) { u in
                let old = try? Data(contentsOf: u)
                if FileManager.default.fileExists(atPath: u.path), old == nil { return }   // there but unreadable: leave it
                if let d = make(old) {
                    try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? d.write(to: u, options: .atomic)
                }
            }
            return err == nil
        }
    }

    /// Writes a whole file (a copy, a spare) without reading what is there.
    @discardableResult
    private func replace(_ url: URL, _ data: Data?) -> Bool {
        guard let data else { return false }
        return onQueue {
            var err: NSError?
            var ok = false
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
                try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                ok = (try? data.write(to: u, options: .atomic)) != nil
            }
            return ok && err == nil
        }
    }

    /// What to do with iCloud's conflict versions: merge every one that reads
    /// — the current file and the versions — and settle the versions. A version
    /// that is there but does not read is removed; one that could not be had
    /// (nil, not downloaded) is left for later. 0.12: a current file that does
    /// not read is replaced by the best of the versions that do; when nothing
    /// reads at all, nothing is written or settled.
    public static func settlePlan<T: Codable>(current: Data?, versions: [Data?], merge: ([T]) -> T?) -> (write: T?, settle: [Int]) {
        var all: [T] = current.flatMap { try? JSONDecoder.watchLater.decode(T.self, from: $0) }.map { [$0] } ?? []
        var settle: [Int] = []
        for (i, d) in versions.enumerated() {
            guard let d else { continue }
            if let t = try? JSONDecoder.watchLater.decode(T.self, from: d) { all.append(t) }
            settle.append(i)
        }
        guard !settle.isEmpty, !all.isEmpty else { return (nil, []) }
        return (merge(all), settle)
    }

    /// Two devices wrote at once and iCloud kept both: load, merge and write in
    /// one coordinated write on the queue, and settle the versions that were merged.
    private func settleConflicts<T>(_ url: URL, _ type: T.Type, merge: @escaping ([T]) -> T?) where T: Codable {
        guard let found = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !found.isEmpty else { return }
        onQueue {
            guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else { return }
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &err) { u in
                let plan: (write: T?, settle: [Int]) = ReadingShelf.settlePlan(
                    current: try? Data(contentsOf: u), versions: conflicts.map { try? Data(contentsOf: $0.url) }, merge: merge)
                guard let m = plan.write, let d = try? JSONEncoder.watchLater.encode(m) else { return }
                guard (try? d.write(to: u, options: .atomic)) != nil else { return }
                for i in plan.settle {
                    conflicts[i].isResolved = true
                    try? conflicts[i].remove()
                }
            }
        }
    }

    /// Unsettled conflict versions are waiting for this file.
    static func hasConflicts(_ url: URL) -> Bool {
        !(NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).isEmpty
    }

    private func delete(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) || CloudFile.state(url) != .none else { return }
        onQueue {
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &err) { u in
                try? FileManager.default.removeItem(at: u)
            }
        }
    }

    // MARK: The copy

    public func read(_ id: String) -> ReadingCopy? {
        let u = copyURL(id)
        // A copy still in iCloud is waited for elsewhere — never on this thread.
        guard CloudFile.state(u) == .here, let data = load(u),
              let c = try? JSONDecoder.watchLater.decode(ReadingCopy.self, from: data), !c.blocks.isEmpty else { return nil }
        return c
    }

    /// Replaces the copy (off the main thread; the old one is never read first).
    /// Answers whether it is on disk now.
    @discardableResult
    public func write(_ c: ReadingCopy) -> Bool {
        replace(copyURL(c.id), try? JSONEncoder.watchLater.encode(c))
    }

    /// A copy made without being asked for (0.12: at save time, or by the
    /// page opening): written only when there is no copy at all — here or
    /// still in iCloud. An existing copy is replaced only by "Make a new copy".
    /// Answers whether it was written. Call it on `ReadingShelf.queue`.
    @discardableResult
    public func writeIfMissing(_ c: ReadingCopy, replacingUnreadable: Bool = false) -> Bool {
        onQueue {
            switch CloudFile.state(copyURL(c.id)) {
            case .inCloud: return false
            // A file there counts as a copy, even one that does not read —
            // only opening the card (which shows why) may replace that one.
            case .here: if !replacingUnreadable || read(c.id) != nil { return false }
            case .none: break
            }
            return write(c)
        }
    }

    /// The copy file's date (it tells a changed copy from a counted one).
    public func copyDate(_ id: String) -> Date? {
        (try? URL(fileURLWithPath: copyURL(id).path).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// What is known about a card's copy for its reading time (0.12): none,
    /// still in iCloud (asked for now), unchanged since `knownDate`, or
    /// counted — its words and its file's date. Off the main thread.
    public func wordLook(_ id: String, knownDate: Date?) -> WordLook {
        let u = copyURL(id)
        switch CloudFile.state(u) {
        case .none: return .none
        case .inCloud:
            try? FileManager.default.startDownloadingUbiquitousItem(at: u)
            return .inCloud
        case .here:
            // Two devices made a copy at once: the better one stays (0.12).
            if ReadingShelf.hasConflicts(u) { settleConflicts(u, ReadingCopy.self, merge: ReadingCopy.best) }
            let date = copyDate(id) ?? .distantPast
            if let knownDate, knownDate == date { return .unchanged }
            guard let c = read(id) else { return .none }
            return .counted(words: c.words, date: date)
        }
    }

    /// "Make a new copy": the old copy waits beside it, for Undo, until the next launch.
    public func keepSpare(_ c: ReadingCopy) { replace(spareURL(c.id), try? JSONEncoder.watchLater.encode(c)) }
    public func dropSpare(_ id: String) { delete(spareURL(id)) }
    /// At launch: spares from earlier "Make a new copy" go.
    public func dropAllSpares() { for (id, _) in files(ending: ".prev.json") { dropSpare(id) } }

    /// Is there a copy, and is it on this device yet?
    public func copyState(_ id: String) -> CloudState { CloudFile.state(copyURL(id)) }

    /// Asks iCloud for the copy and waits for it, at most `seconds`.
    public func fetchCopy(_ id: String, seconds: Double) async -> ReadingCopy? {
        guard await CloudFile.download(copyURL(id), seconds: seconds) else { return nil }
        return read(id)
    }

    // MARK: The place he left off

    public func position(_ id: String) -> ReadingPosition? {
        let u = posURL(id)
        guard CloudFile.state(u) == .here else { return nil }
        settleConflicts(u, ReadingPosition.self, merge: ReadingPosition.merged)
        guard let data = load(u) else { return nil }
        return try? JSONDecoder.watchLater.decode(ReadingPosition.self, from: data)
    }

    /// Is the place on this device, only in iCloud, or nowhere yet?
    public func positionState(_ id: String) -> CloudState { CloudFile.state(posURL(id)) }

    /// A newer place may be in iCloud: the file is not here, or what is here
    /// is an older download (round 3, finding 2).
    public func positionNeedsCloud(_ id: String) -> Bool {
        let u = posURL(id)
        switch CloudFile.state(u) {
        case .none: return false
        case .inCloud: return true
        case .here: return !CloudFile.isCurrent(u)
        }
    }

    /// The newest place on file. On this device: read now (and iCloud asked
    /// for a newer one, for next time). Only in iCloud: waited for, at most
    /// `seconds`. Nowhere: nothing to wait for.
    public func freshPosition(_ id: String, seconds: Double = 2) async -> ReadingPosition? {
        let u = posURL(id)
        if CloudFile.state(u) == .none { return nil }
        if positionNeedsCloud(id) { _ = await CloudFile.download(u, seconds: seconds) }
        return position(id)
    }

    /// Writes the place unless the file already holds a later one, and returns
    /// what is on file afterwards — an older place never covers a newer one.
    /// Nil when the file is only in iCloud and did not come within `wait`
    /// seconds: nothing was written, keep the place and try again later.
    @discardableResult
    public func setPosition(_ id: String, _ p: ReadingPosition, wait: Double = 2) -> ReadingPosition? {
        let mine = ReadingPosition(at: min(max(p.at, 0), 1), savedAt: p.savedAt)
        let box = Box(mine)
        let ok = merge(posURL(id), wait: wait) { old in
            if let old, let o = try? JSONDecoder.watchLater.decode(ReadingPosition.self, from: old), o.savedAt > mine.savedAt {
                box.value = o
                return nil
            }
            return try? JSONEncoder.watchLater.encode(mine)
        }
        return ok ? box.value : nil
    }

    public func setPosition(_ id: String, _ at: Double) { setPosition(id, ReadingPosition(at: at)) }

    /// Every saved place on this device, by card id — for the progress lines in
    /// Read. Places still only in iCloud are asked for, and arrive next time.
    public func positions() -> [String: ReadingPosition] {
        var out: [String: ReadingPosition] = [:]
        for (id, u) in files(ending: ".pos.json") {
            if CloudFile.state(u) == .inCloud { try? FileManager.default.startDownloadingUbiquitousItem(at: u); continue }
            if let p = position(id) { out[id] = p }
        }
        return out
    }

    // MARK: Mark places (beside the list, so an older app cannot lose them)

    /// Mark id → its place, for one card.
    public func markPlaces(_ id: String) -> [String: Double] {
        let u = marksURL(id)
        guard CloudFile.state(u) == .here else { return [:] }
        settleConflicts(u, [String: Double].self) { ReadingShelf.mergedMarks($0) }
        guard let data = load(u) else { return [:] }
        return (try? JSONDecoder.watchLater.decode([String: Double].self, from: data)) ?? [:]
    }

    /// False when the file is only in iCloud and did not come within `wait`
    /// seconds: nothing was written (never a replacement) — keep the places
    /// and try again at the next look.
    @discardableResult
    public func setMarkPlaces(_ id: String, _ places: [String: Double], wait: Double = 5) -> Bool {
        merge(marksURL(id), wait: wait) { old in
            var all = old.flatMap { try? JSONDecoder.watchLater.decode([String: Double].self, from: $0) } ?? [:]
            for (k, v) in places { all[k] = min(max(v, 0), 1) }
            return try? JSONEncoder.watchLater.encode(all)
        }
    }

    @discardableResult
    public func setMarkPlace(_ id: String, mark: String, at: Double) -> Bool { setMarkPlaces(id, [mark: at]) }

    /// Two devices wrote at once: every mark's place is kept (the first
    /// version's place wins for a mark in both).
    public static func mergedMarks(_ all: [[String: Double]]) -> [String: Double] {
        var out: [String: Double] = [:]
        for m in all { out.merge(m) { mine, _ in mine } }
        return out
    }

    /// What changed on the shelf since the last look: only files whose date
    /// differs from `known` (file name → date) are read. Call it off the main thread.
    public func scan(known: [String: Date]) -> ShelfScan {
        var out = ShelfScan()
        for (ending, isPlace) in [(".pos.json", true), (".marks.json", false)] {
            for (id, u) in files(ending: ending) {
                if CloudFile.state(u) == .inCloud { try? FileManager.default.startDownloadingUbiquitousItem(at: u); continue }
                let date = (try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                out.dates[u.lastPathComponent] = date
                if known[u.lastPathComponent] == date, !ReadingShelf.hasConflicts(u) { continue }
                if isPlace { if let p = position(id) { out.positions[id] = p } }
                else { let m = markPlaces(id); if !m.isEmpty { out.marks[id] = m } }
            }
        }
        return out
    }

    /// Every card's mark places, by card id.
    public func allMarkPlaces() -> [String: [String: Double]] {
        var out: [String: [String: Double]] = [:]
        for (id, u) in files(ending: ".marks.json") {
            if CloudFile.state(u) == .inCloud { try? FileManager.default.startDownloadingUbiquitousItem(at: u); continue }
            let m = markPlaces(id)
            if !m.isEmpty { out[id] = m }
        }
        return out
    }

    // MARK: Gone for good

    /// The card is finally gone (its tombstone has expired): its copy, place
    /// and mark places go with it.
    public func remove(_ id: String) {
        for u in [copyURL(id), posURL(id), marksURL(id), spareURL(id)] { delete(u) }
    }

    /// Card id → file, for every file with that ending — on this device or
    /// still only in iCloud (".<name>.icloud" on the iPhone).
    private func files(ending: String) -> [(String, URL)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var out: [(String, URL)] = []
        for raw in names {
            var n = raw
            if n.hasPrefix("."), n.hasSuffix(".icloud") { n = String(n.dropFirst().dropLast(".icloud".count)) }
            guard n.hasSuffix(ending) else { continue }
            out.append((String(n.dropLast(ending.count)), folder.appendingPathComponent(n)))
        }
        return out
    }
}

/// A copy's word count as a look at the shelf found it (see `wordLook`).
public enum WordLook: Equatable, Sendable {
    case none, inCloud, unchanged
    case counted(words: Int, date: Date)
}

/// A value set inside a coordinated write.
private final class Box<T> { var value: T; init(_ v: T) { value = v } }

/// What a look at the shelf found: changed places and mark places, and every
/// file's date, so the next look skips what did not change.
public struct ShelfScan: Sendable {
    public var positions: [String: ReadingPosition] = [:]
    public var marks: [String: [String: Double]] = [:]
    public var dates: [String: Date] = [:]
    public init() {}
}

/// iCloud Drive's files: on this device yet, or only in iCloud — and fetching one.
public enum CloudFile {
    public static func state(_ url: URL) -> CloudState {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            // A fresh URL: resource values are cached per URL.
            let u = URL(fileURLWithPath: url.path)
            if let s = try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus,
               s == .notDownloaded { return .inCloud }
            return .here
        }
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        return fm.fileExists(atPath: placeholder.path) ? .inCloud : .none
    }

    /// The newest version is on this device (or the file is not in iCloud at all).
    public static func isCurrent(_ url: URL) -> Bool {
        let u = URL(fileURLWithPath: url.path)
        guard let s = try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
        else { return true }
        return s == .current
    }

    /// The same as `download`, for the file queue: blocks its thread (never the main one).
    public static func downloadBlocking(_ url: URL, seconds: Double) -> Bool {
        if state(url) == .none { return false }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        let until = Date().addingTimeInterval(seconds)
        while Date() < until {
            if state(url) == .here, isCurrent(url) { return true }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return state(url) == .here
    }

    /// Starts the download and waits until the newest version is here, at most
    /// `seconds`. True when the file is here to read (possibly an older version).
    public static func download(_ url: URL, seconds: Double) async -> Bool {
        if state(url) == .none { return false }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        let until = Date().addingTimeInterval(seconds)
        while true {
            let st = state(url)
            if st == .none { return false }
            if st == .here {
                let u = URL(fileURLWithPath: url.path)
                let s = try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
                if s == nil || s == .current || Date() >= until { return true }
            }
            if Date() >= until { return false }
            do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return false }   // cancelled
        }
    }
}

public extension Library {
    /// Puts back the places of marks made while reading, from the side files,
    /// where an older app (0.10) re-wrote the list without them. A place the
    /// list already has is left as it is.
    func withPlaces(_ places: [String: [String: Double]]) -> Library {
        guard !places.isEmpty else { return self }
        var l = self
        for i in l.items.indices {
            guard let byMark = places[l.items[i].id] else { continue }
            for k in l.items[i].marks.indices where l.items[i].marks[k].at == nil {
                if let a = byMark[l.items[i].marks[k].id] { l.items[i].marks[k].at = a }
            }
        }
        return l
    }
}

// MARK: - The extractor

public enum Readability {

    /// Fewer words than this is not an article we can show (a paywall teaser,
    /// a page built by scripts, a menu).
    public static let minWords = 60

    /// The article's text, or nil when there is no clean text to be had.
    /// `title` drops a first heading that only repeats the card's title.
    public static func extract(_ html: String, title: String? = nil, minWords: Int = Readability.minWords) -> [ReadBlock]? {
        let root = Tree.parse(clean(html))
        guard let main = pickMain(root) else { return nil }
        var out = Emitter()
        out.walk(main)
        out.flush()
        var blocks = out.blocks.filter { !isJunkLine($0.text) }
        if let t = title.map(fold), !t.isEmpty, let first = blocks.first, first.kind == .heading, fold(first.text) == t {
            blocks.removeFirst()
        }
        let words = blocks.reduce(0) { $0 + self.words($1.text) }
        return words >= minWords ? blocks : nil
    }

    static func words(_ s: String) -> Int {
        s.split(whereSeparator: { $0.isWhitespace }).filter { $0.contains(where: \.isLetter) }.count
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Whole elements that are never the article.
    static func clean(_ html: String) -> String {
        var s = html
        for p in [#"(?s)<!--.*?-->"#, #"(?is)<head\b.*?</head>"#, #"(?is)<script\b.*?</script>"#,
                  #"(?is)<style\b.*?</style>"#, #"(?is)<noscript\b.*?</noscript>"#, #"(?is)<template\b.*?</template>"#,
                  #"(?is)<svg\b.*?</svg>"#, #"(?is)<iframe\b.*?</iframe>"#, #"(?is)<select\b.*?</select>"#] {
            s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression)
        }
        return s
    }

    /// Short lines that are furniture, not writing.
    static func isJunkLine(_ s: String) -> Bool {
        let t = fold(s)
        if t.isEmpty { return true }
        let junk: Set<String> = ["advertisement", "ad", "share", "share this", "share this article", "read more",
                                 "subscribe", "sign up", "continue reading", "related", "related articles",
                                 "comments", "leave a comment", "skip to content", "menu"]
        return junk.contains(t)
    }

    // MARK: Finding the article

    /// <article> first (the one with the most paragraph text), then <main>,
    /// then the element holding the densest run of paragraphs.
    static func pickMain(_ root: Node) -> Node? {
        let enough = 200
        let articles = root.all { $0.name == "article" && !$0.isJunk }
        if let best = articles.max(by: { $0.paragraphChars < $1.paragraphChars }), best.paragraphChars >= enough {
            return best
        }
        let mains = root.all { ($0.name == "main" || $0.attrs["role"] == "main") && !$0.isJunk }
        if let best = mains.max(by: { $0.paragraphChars < $1.paragraphChars }), best.paragraphChars >= enough {
            return best
        }
        var score: [ObjectIdentifier: (Node, Double)] = [:]
        for p in root.all({ $0.name == "p" && !$0.isJunk }) {
            let n = Double(p.text.count)
            guard n >= 25 else { continue }
            if let parent = p.parent {
                score[ObjectIdentifier(parent), default: (parent, 0)].1 += n
                if let grand = parent.parent { score[ObjectIdentifier(grand), default: (grand, 0)].1 += n / 2 }
            }
        }
        return score.values.max(by: { $0.1 < $1.1 })?.0
    }

    // MARK: A small, forgiving HTML tree

    final class Node {
        let name: String
        let attrs: [String: String]
        weak var parent: Node?
        var children: [Child] = []
        /// Navigation, ads, sharing, comments — left out with everything inside.
        var isJunk = false
        /// Junk only by its class or id ("layout with-sidebar", "nav-wrapper")
        /// or a page-wide <form>: let back in when it holds real writing.
        var softJunk = false
        init(_ name: String, _ attrs: [String: String]) { self.name = name; self.attrs = attrs }

        enum Child { case node(Node), text(String) }

        func all(_ keep: (Node) -> Bool) -> [Node] {
            var out: [Node] = []
            var stack: [Node] = [self]
            while let n = stack.popLast() {
                if n.isJunk { continue }
                if keep(n) { out.append(n) }
                for c in n.children.reversed() { if case .node(let k) = c { stack.append(k) } }
            }
            return out
        }

        /// All its words, junk left out, spaces tidied.
        var text: String {
            var s = ""
            func go(_ n: Node) {
                for c in n.children {
                    switch c {
                    case .text(let t): s += t
                    case .node(let k): if !k.isJunk { if k.name == "br" { s += "\n" } else { go(k) } }
                    }
                }
            }
            go(self)
            return Readability.tidy(s)
        }

        /// Letters inside its paragraphs — how much of it is writing.
        var paragraphChars: Int { all { $0.name == "p" }.reduce(0) { $0 + $1.text.count } }

        /// Named as a pointer to other pages or a sale — never the article's own words.
        var pointsElsewhere: Bool {
            let names = ((attrs["class"] ?? "") + " " + (attrs["id"] ?? "")).lowercased()
            let tokens = names.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            let elsewhere: Set<String> = ["related", "promo", "recommended", "sponsored", "outbrain", "taboola"]
            return tokens.contains { elsewhere.contains(String($0)) }
        }

        /// The same, counting boxes that are junk only by name too (never
        /// comments, menus or footers) — is this a wrapper?
        var rawParagraphLetters: Int {
            var n = 0
            var stack: [Node] = [self]
            while let x = stack.popLast() {
                for c in x.children {
                    guard case .node(let k) = c, !(k.isJunk && !k.softJunk) else { continue }
                    if k.name == "p" { n += k.text.count } else { stack.append(k) }
                }
            }
            return n
        }
    }

    static let voidTags: Set<String> = ["br", "img", "hr", "meta", "link", "input", "source", "wbr", "area",
                                        "base", "col", "embed", "param", "track"]
    static let junkTags: Set<String> = ["nav", "footer", "aside", "form", "button", "header", "figure", "menu",
                                        "dialog", "textarea", "label", "picture", "video", "audio", "canvas", "object"]
    static let junkWords: Set<String> = ["comment", "comments", "share", "sharing", "social", "related", "promo",
                                         "advert", "advertisement", "ad", "ads", "newsletter", "subscribe",
                                         "subscription", "cookie", "cookies", "sidebar", "breadcrumb", "breadcrumbs",
                                         "popup", "modal", "banner", "footer", "nav", "navigation", "menu", "signup",
                                         "paywall", "outbrain", "taboola", "sponsored", "recommended", "disqus",
                                         "toolbar", "byline", "author", "tags", "masthead"]
    static let junkRoles: Set<String> = ["navigation", "banner", "complementary", "contentinfo", "dialog", "menu"]

    /// Deeper than this, broken HTML is laid flat — 10,000 unclosed tags must
    /// not overflow the stack when the text is walked (0.11 review, finding 10).
    static let maxDepth = 200
    /// A box named like junk that holds more paragraph letters than this is the
    /// article's wrapper, not junk (0.11 review, finding 6).
    static let wrapperLetters = 500

    enum Tree {
        static func parse(_ html: String) -> Node {
            let root = Node("#root", [:])
            var stack: [Node] = [root]
            var soft: [Node] = []
            let tagRe = try! NSRegularExpression(pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>"#)
            let ns = html as NSString
            var at = 0
            for m in tagRe.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                if m.range.location > at {
                    let t = ns.substring(with: NSRange(location: at, length: m.range.location - at))
                    stack.last!.children.append(.text(Readability.decode(t)))
                }
                at = m.range.location + m.range.length
                let closing = ns.substring(with: m.range(at: 1)) == "/"
                let name = ns.substring(with: m.range(at: 2)).lowercased()
                let rest = ns.substring(with: m.range(at: 3))
                if closing {
                    if let i = stack.lastIndex(where: { $0.name == name }), i > 0 { stack.removeSubrange(i...) }
                    continue
                }
                // A new paragraph or list item ends an open one.
                if (name == "p" || name == "li"), let top = stack.last, top.name == name, stack.count > 1 {
                    stack.removeLast()
                }
                let node = Node(name, attributes(rest))
                node.parent = stack.last
                switch junk(node) {
                case .no: break
                case .soft: node.isJunk = true; node.softJunk = true; soft.append(node)
                case .hard: node.isJunk = true
                }
                stack.last!.children.append(.node(node))
                if !voidTags.contains(name) && !rest.hasSuffix("/") && stack.count < Readability.maxDepth {
                    stack.append(node)
                }
            }
            if at < ns.length { stack.last!.children.append(.text(Readability.decode(ns.substring(from: at)))) }
            admitWrappers(root, soft)
            return root
        }

        /// A box named like junk is let back in only when it is the article's
        /// wrapper: it holds most of the page's writing, or it holds (or is) the
        /// part the article would be taken from. A "related" or "author" box
        /// inside the article stays out (0.11 review round 2).
        static func admitWrappers(_ root: Node, _ soft: [Node]) {
            guard !soft.isEmpty else { return }
            let total = root.rawParagraphLetters
            var keep = Set<ObjectIdentifier>()
            for n in soft {
                let l = n.rawParagraphLetters
                if l > Readability.wrapperLetters && l * 2 > total { keep.insert(ObjectIdentifier(n)) }
            }
            // Where would the article come from with every such box let in?
            for n in soft { n.isJunk = false }
            let best = Readability.pickMain(root)
            for n in soft where !keep.contains(ObjectIdentifier(n)) { n.isJunk = true }
            var up = best
            while let n = up {
                if n.softJunk { n.isJunk = false }
                up = n.parent
            }
            for n in soft where keep.contains(ObjectIdentifier(n)) { n.isJunk = false }
            // Inside the article: a box named like junk ("sidebar-note") that holds
            // real writing is part of it — unless its name says it points elsewhere.
            guard let best else { return }
            for n in soft where n.isJunk && n.rawParagraphLetters > Readability.wrapperLetters && !n.pointsElsewhere {
                var p = n.parent
                while let x = p, x !== best { p = x.parent }
                if p != nil { n.isJunk = false }
            }
        }

        static func attributes(_ s: String) -> [String: String] {
            let re = try! NSRegularExpression(pattern: #"([a-zA-Z_:][a-zA-Z0-9_:.-]*)(?:\s*=\s*("([^"]*)"|'([^']*)'|([^\s"'>]+)))?"#)
            let ns = s as NSString
            var out: [String: String] = [:]
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                let key = ns.substring(with: m.range(at: 1)).lowercased()
                var v = ""
                for g in 3...5 where m.range(at: g).location != NSNotFound { v = ns.substring(with: m.range(at: g)) }
                if out[key] == nil { out[key] = v }
            }
            return out
        }

        enum Junk { case no, soft, hard }

        static func junk(_ n: Node) -> Junk {
            if ["article", "main", "body", "html"].contains(n.name) { return .no }
            // ASP.NET pages wrap the whole page in one form.
            if n.name == "form" { return .soft }
            if junkTags.contains(n.name) { return .hard }
            if n.attrs["hidden"] != nil || n.attrs["aria-hidden"] == "true" { return .hard }
            if let r = n.attrs["role"], junkRoles.contains(r.lowercased()) { return .hard }
            if let style = n.attrs["style"]?.lowercased().replacingOccurrences(of: " ", with: ""),
               style.contains("display:none") { return .hard }
            let names = ((n.attrs["class"] ?? "") + " " + (n.attrs["id"] ?? "")).lowercased()
            let tokens = names.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            // Comments stay out however long they are ("commentary" is writing).
            if tokens.contains(where: { $0 == "disqus" || ($0.hasPrefix("comment") && !$0.hasPrefix("commentar")) }) {
                return .hard
            }
            return tokens.contains { junkWords.contains($0) || $0.hasPrefix("share") } ? .soft : .no
        }
    }

    // MARK: Writing the blocks out

    struct Emitter {
        var blocks: [ReadBlock] = []
        var loose = ""

        mutating func flush() {
            let t = Readability.tidy(loose)
            loose = ""
            // Words lying loose in a box only count when they make a sentence.
            if Readability.words(t) >= 6 { blocks.append(ReadBlock(.paragraph, t)) }
        }

        static let blockTags: Set<String> = ["div", "section", "article", "main", "ul", "ol", "table", "tr", "td",
                                             "th", "dl", "dt", "dd", "pre", "hr", "center", "details", "summary",
                                             "tbody", "thead"]

        mutating func walk(_ n: Node) {
            var number = 0
            for c in n.children {
                switch c {
                case .text(let t):
                    loose += t
                case .node(let k):
                    if k.isJunk { continue }
                    switch k.name {
                    case "h1", "h2", "h3", "h4", "h5", "h6":
                        flush()
                        let t = k.text
                        if !t.isEmpty { blocks.append(ReadBlock(.heading, t, level: Int(k.name.dropFirst()))) }
                    case "p":
                        flush()
                        let t = k.text
                        if !t.isEmpty { blocks.append(ReadBlock(.paragraph, t)) }
                    case "blockquote":
                        flush()
                        let paras = k.all { $0.name == "p" }.map(\.text).filter { !$0.isEmpty }
                        let t = paras.isEmpty ? k.text : paras.joined(separator: "\n\n")
                        if !t.isEmpty { blocks.append(ReadBlock(.quote, t)) }
                    case "li":
                        flush()
                        number += 1
                        // Its own words; a list inside it follows as items of its own.
                        let own = Node("li", [:])
                        own.children = k.children.filter {
                            if case .node(let x) = $0, x.name == "ul" || x.name == "ol" { return false }
                            return true
                        }
                        let t = own.text
                        if !t.isEmpty { blocks.append(ReadBlock(.item, t, number: n.name == "ol" ? number : nil)) }
                        for case .node(let x) in k.children where (x.name == "ul" || x.name == "ol") && !x.isJunk { walk(x) }
                    case "br":
                        loose += "\n"
                    case "img":
                        continue
                    default:
                        if Emitter.blockTags.contains(k.name) {
                            flush(); walk(k); flush()
                        } else {
                            walk(k)
                        }
                    }
                }
            }
        }
    }

    // MARK: Bytes to text

    /// A page's bytes as text, in the page's own character set: the server's
    /// word for it, then the page's <meta charset>, then UTF-8 (a stray broken
    /// byte kept as UTF-8), and only then Windows Latin-1 (0.11 review, finding 8).
    public static func text(_ data: Data, encodingName: String?) -> String {
        if let n = encodingName, let e = encoding(named: n), let s = String(data: data, encoding: e) { return s }
        if let n = metaCharset(data), let e = encoding(named: n), let s = String(data: data, encoding: e) { return s }
        if let s = String(data: data, encoding: .utf8) { return s }
        let lossy = String(decoding: data, as: UTF8.self)
        // Real Latin-1 breaks nearly every letter beyond ASCII; UTF-8 with a
        // stray broken byte (a capped download) still has its good ones.
        var broken = 0, good = 0
        for u in lossy.unicodeScalars where u.value > 127 { if u == "\u{FFFD}" { broken += 1 } else { good += 1 } }
        if broken <= good { return lossy }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? lossy
    }

    static func encoding(named raw: String) -> String.Encoding? {
        let n = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
        // Browsers read "Latin-1" as Windows Latin-1, which has the curly quotes.
        if ["iso-8859-1", "iso8859-1", "latin1", "latin-1", "us-ascii", "ascii"].contains(n) { return .windowsCP1252 }
        let cf = CFStringConvertIANACharSetNameToEncoding(n as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    /// <meta charset="…"> or <meta http-equiv … content="text/html; charset=…">, near the top.
    static func metaCharset(_ data: Data) -> String? {
        let head = String(decoding: data.prefix(8_192), as: UTF8.self)
        guard let r = head.range(of: #"(?i)<meta[^>]*charset\s*=\s*["']?\s*([A-Za-z0-9_.:-]+)"#, options: .regularExpression)
        else { return nil }
        let m = String(head[r])
        guard let eq = m.range(of: "charset", options: .caseInsensitive) else { return nil }
        let tail = m[eq.upperBound...].drop { $0 == "=" || $0 == " " || $0 == "\"" || $0 == "'" }
        let name = tail.prefix { $0.isLetter || $0.isNumber || "_.:-".contains($0) }
        return name.isEmpty ? nil : String(name)
    }

    // MARK: Words

    /// Spaces and line ends as a reader expects them.
    static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"[ \t\r\u{00A0}]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" *\n *"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "mdash": "—", "ndash": "–",
        "hellip": "…", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "laquo": "«", "raquo": "»",
        "copy": "©", "middot": "·", "bull": "•", "eacute": "é", "auml": "ä", "ouml": "ö", "uuml": "ü",
        "aring": "å", "Auml": "Ä", "Ouml": "Ö", "Aring": "Å", "szlig": "ß", "times": "×", "deg": "°",
    ]

    /// &amp; &#8217; &#x2019; and the common named ones. Line ends in the
    /// source are only spaces in HTML.
    static func decode(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\n", with: " ")
        guard t.contains("&") else { return t }
        let re = try! NSRegularExpression(pattern: #"&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);"#)
        let ns = t as NSString
        var out = ""
        var at = 0
        for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at))
            let code = ns.substring(with: m.range(at: 1))
            var rep: String?
            if code.hasPrefix("#x") || code.hasPrefix("#X") {
                rep = UInt32(code.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else if code.hasPrefix("#") {
                rep = UInt32(code.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            } else {
                rep = named[code]
            }
            out += rep ?? ns.substring(with: m.range)
            at = m.range.location + m.range.length
        }
        out += ns.substring(from: at)
        t = out
        return t
    }
}

public extension Library {
    /// Only the cards that pass — the Watch and Read tabs each see their half.
    func only(_ keep: (Video) -> Bool) -> Library {
        var l = self
        l.items = items.filter(keep)
        return l
    }
    /// What plays: videos and podcasts — the Watch tab.
    var watching: Library { only { $0.kind.isTimed } }
    /// What is read: articles and pages — the Read tab.
    var reading: Library { only { !$0.kind.isTimed } }
}
