import Foundation
import SwiftUI
import WatchLaterCore

/// Everything the app knows, and the only thing allowed to touch the file.
@MainActor
final class Store: ObservableObject {

    @Published private(set) var library = Library()
    @Published var toast: Toast?
    @Published var busy: String?
    @Published private(set) var syncPlace = "This device"
    @Published private(set) var thumbTick = 0     // bumped when a picture lands
    /// What was said, by video id — beside the list, so both devices share it.
    @Published private(set) var transcripts: [String: Transcript] = [:]
    /// A summary being made, per card: what it is doing now ("Reading part 2 of 5…").
    @Published var digesting: [String: String] = [:]
    /// Why the last try for a card did not work — said under its button.
    @Published var digestTrouble: [String: String] = [:]
    let transcriptShelf: TranscriptShelf
    /// The hidden player that fetches captions (never in a test run).
    let fetcher: TranscriptFetcher

    let isTestRun: Bool
    /// No network in a test run: cards keep what the seed gave them.
    let offline: Bool
    private let file: LibraryFile
    let root: URL
    private var query: NSMetadataQuery?
    private var toastWork: Task<Void, Never>?

    static let appGroup = "group.com.schabbauer.AMSWatchLater"
    static let container = "iCloud.com.schabbauer.AMSWatchLater"

    /// YES only in a build carrying the iCloud entitlements (see project.yml).
    static var usesICloud: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "WatchLaterUsesICloud") as? String) == "YES"
    }

    // MARK: Where the file lives

    init(root: URL? = nil) {
        let args = ProcessInfo.processInfo.arguments
        isTestRun = args.contains("-uiTesting") || args.contains("-scratch")
        // -scratch: a throwaway list WITH the network — for trying real links
        // by hand without ever touching his own list.
        offline = args.contains("-uiTesting")
        let home = root ?? Store.defaultRoot(freshForTests: isTestRun)
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        self.root = home
        file = LibraryFile(url: home.appendingPathComponent("watchlater.json"))
        transcriptShelf = TranscriptShelf(folder: home.appendingPathComponent("Transcripts", isDirectory: true))
        fetcher = TranscriptFetcher(shelf: transcriptShelf)
        syncPlace = home.path.contains("Mobile Documents") ? "iCloud Drive" : "This device"
        // A UI test exports into a throwaway vault inside the test's own folder.
        if isTestRun { ObsidianShelf.testVault = home.appendingPathComponent("Vault", isDirectory: true) }
        if isTestRun, args.contains("-seed") {
            file.write(Store.seed(), version: Guide.appVersion)
            transcriptShelf.write(Store.seedTranscript())
        }
        reload()
        // -scratch only: "-scratchAdd <link>" saves a link at launch, so a real
        // video can be tried in a throwaway list without tapping through Add.
        if args.contains("-scratch"), let i = args.firstIndex(of: "-scratchAdd"), i + 1 < args.count {
            let link = args[i + 1]
            Task { let r = await self.add(text: link); self.say(r.line); self.lookForTranscripts() }
        }
        adoptLocalListIfCloudIsEmpty()
        backUpDaily()
        watchForChanges()
    }

    /// Build 6 kept the list on the device (it shipped without the iCloud
    /// entitlement). The first build that CAN see iCloud finds that list here
    /// and carries it over, so nothing he imported has to be imported twice.
    private func adoptLocalListIfCloudIsEmpty() {
        guard !isTestRun, syncPlace == "iCloud Drive", library.live.isEmpty else { return }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AMSWatchLater", isDirectory: true)
        let local = LibraryFile(url: support.appendingPathComponent("watchlater.json")).read()
        guard !local.live.isEmpty else { return }
        library = file.write(local, version: Guide.appVersion)
        say("Moved \(local.live.count) videos into iCloud")
    }

    private static func defaultRoot(freshForTests: Bool) -> URL {
        let fm = FileManager.default
        if freshForTests {
            return fm.temporaryDirectory.appendingPathComponent("AMSWatchLater-UITest-\(UUID().uuidString)")
        }
        // One file in iCloud Drive means the phone and the Mac are literally
        // reading the same list. No cloud? The list stays on this device.
        if usesICloud, let cloud = fm.url(forUbiquityContainerIdentifier: container) {
            return cloud.appendingPathComponent("Documents", isDirectory: true)
        }
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("AMSWatchLater", isDirectory: true)
    }

    /// What was "said" in the seeded Raycast video — so a UI test can prove that
    /// Find searches transcripts, without the network.
    static func seedTranscript() -> Transcript {
        Transcript(videoId: "seedfifteen", lines: [
            .init(t: 12_000, s: "Welcome back to the channel"),
            .init(t: 95_000, s: "the hyper key is caps lock and it changes everything"),
            .init(t: 412_000, s: "snippets are where the real time saving is"),
        ])
    }

    /// Three videos of known lengths, so a UI test can prove the time slots.
    static func seed() -> Library {
        func v(_ id: String, _ title: String, _ channel: String, _ seconds: Int, daysAgo: Double) -> Video {
            var x = Video(videoId: id, url: YouTube.watchURL(for: id), title: title, channel: channel,
                          seconds: seconds, savedAt: Date().addingTimeInterval(-daysAgo * 86_400))
            x.id = "seed-\(id)"
            return x
        }
        var fifteen = v("seedfifteen", "Fifteen minutes of Raycast", "Raycast", 15 * 60, daysAgo: 1)
        fifteen.marks = [Mark(seconds: 95, text: "Hyper key = Caps Lock"),
                         Mark(seconds: 412, text: "Snippets with {date}")]
        var article = Video(videoId: nil, url: "https://example.com/sleep", title: "Why we sleep, in eight minutes",
                            channel: "The Paper", seconds: 8 * 60, savedAt: Date().addingTimeInterval(-2 * 86_400),
                            kind: .article)
        article.id = "seed-article"
        article.blurb = "What a night of sleep does for memory, and the three habits that help most."
        fifteen.tags = ["Raycast"]
        article.tags = ["Brain & body"]
        var fifty = v("seedfifty00", "Fifty minutes of brain science", "Anders Hansen", 50 * 60, daysAgo: 100)
        fifty.tags = ["Brain & body"]
        // One thing already in the Library, with marks and a note, so the
        // Library, Topics and Find tabs have something to show in a test run.
        var lecture = v("seedlecture", "Basics of Biology · Lecture 1", "Peterson Academy", 61 * 60, daysAgo: 6)
        lecture.watchedAt = Date().addingTimeInterval(-86_400)
        lecture.tags = ["Brain & body", "Biology"]
        // Written five days ago, so Review has them to bring back.
        let fiveDaysAgo = Date().addingTimeInterval(-5 * 86_400)
        lecture.marks = [Mark(seconds: 1390, text: "Insulin is the master switch for storing energy", createdAt: fiveDaysAgo),
                         Mark(seconds: 2210, text: "Mitochondria: why cold and exercise help", createdAt: fiveDaysAgo)]
        lecture.digest = Digest(
            summary: "A first lecture on how the body stores and uses energy. Insulin decides whether energy is stored or burned, and the mitochondria turn food into usable energy. Cold and exercise both make the body build more of them.",
            points: ["Insulin is the switch between storing and burning energy.",
                     "Mitochondria turn food into the energy cells use.",
                     "Cold exposure and exercise both grow new mitochondria."],
            questions: [.init(question: "What does insulin decide?", answer: "Whether the body stores energy or burns it."),
                        .init(question: "Why do cold and exercise help?", answer: "They make the body build more mitochondria.")],
            madeAt: Date().addingTimeInterval(-86_400))
        lecture.body = "Ask about insulin and sleep."
        return Library(items: [
            v("seedfour000", "Four minutes on knots", "Rope Club", 4 * 60, daysAgo: 0),
            fifteen,
            article,
            fifty,
            lecture,
        ])
    }

    // MARK: Load & save

    func reload() {
        library = file.read()
        transcripts = transcriptShelf.all()
        drainInbox()
        Task { await resolveBare(); await fetchThumbs() }
        lookForTranscripts()
    }

    /// Ask the hidden player about every video that has no transcript yet.
    func lookForTranscripts(force: Bool = false) {
        guard !offline else { return }
        fetcher.onSaved = { [weak self] id in
            guard let self else { return }
            if let t = self.transcriptShelf.read(id) { self.transcripts[id] = t }
        }
        let ids = library.live.filter { $0.kind == .video && !$0.countsAsShort }.compactMap(\.videoId)
        fetcher.enqueue(ids)
    }

    /// Saved searches — in the list file, so they travel to the other device.
    func saveSearch(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, !library.liveSearches.contains(where: { Shelf.fold($0.query) == Shelf.fold(q) }) else { return }
        commit { $0.searches.append(SavedSearch(query: q)) }
        say("Search saved")
    }

    func removeSearch(_ s: SavedSearch) {
        commit { lib in
            if let i = lib.searches.firstIndex(where: { $0.id == s.id }) {
                lib.searches[i].deletedAt = Date(); lib.searches[i].modifiedAt = Date()
            }
        }
        say("Search removed", undo: { [weak self] in
            self?.commit { lib in
                if let i = lib.searches.firstIndex(where: { $0.id == s.id }) {
                    lib.searches[i].deletedAt = nil; lib.searches[i].modifiedAt = Date()
                }
            }
        })
    }

    /// Applies a change and writes it — merged against the file first, so the
    /// other device's work is never flattened by this one's copy.
    private func commit(_ change: (inout Library) -> Void) {
        var lib = library
        change(&lib)
        library = file.write(lib, version: Guide.appVersion)
    }

    private func stamp(_ id: String, _ change: (inout Video) -> Void) {
        commit { lib in
            guard let i = lib.items.firstIndex(where: { $0.id == id }) else { return }
            change(&lib.items[i])
            lib.items[i].modifiedAt = Date()
        }
    }

    /// One dated copy a day, beside the file — and a copy is never replaced by
    /// a smaller one, so a list that was emptied by mistake still has yesterday.
    private func backUpDaily() {
        guard !isTestRun, !library.live.isEmpty else { return }
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let day = ISO8601DateFormatter.day.string(from: Date())
        let target = folder.appendingPathComponent("watchlater-\(day).json")
        if let raw = try? Data(contentsOf: target),
           let old = try? JSONDecoder.watchLater.decode(Library.self, from: raw),
           old.live.count > library.live.count { return }
        if let payload = try? JSONEncoder.watchLater.encode(library) {
            try? payload.write(to: target, options: .atomic)
        }
    }

    func backups() -> [URL] {
        let folder = root.appendingPathComponent("Backups", isDirectory: true)
        let list = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return list.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    // MARK: Hearing the other device

    private func watchForChanges() {
        guard !isTestRun, syncPlace == "iCloud Drive" else { return }
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, "watchlater.json")
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.cloudFileChanged() }
        }
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.cloudFileChanged() }
        }
        q.start()
        query = q
    }

    private func cloudFileChanged() {
        // A file another device wrote may only be a placeholder here yet.
        try? FileManager.default.startDownloadingUbiquitousItem(at: file.url)
        let fresh = file.read()
        if fresh != library {
            library = fresh
            Task { await resolveBare(); await fetchThumbs() }
        }
    }

    // MARK: Adding

    struct Added {
        var added = 0, duplicates = 0, refused = 0, fromPlaylist = false
        var line: String {
            if added == 0 && duplicates > 0 && refused == 0 { return duplicates == 1 ? "Already on the list" : "All already on the list" }
            if added == 0 && refused > 0 { return "Could not read that link" }
            var s = added == 1 ? "Added" : "Added \(added)"
            if fromPlaylist { s += " from a playlist" }
            if duplicates > 0 { s += " · \(duplicates) already here" }
            if refused > 0 { s += " · \(refused) unreadable" }
            return s
        }
    }

    /// The paste box, the share sheet, Safari and Raycast all come through
    /// here, so a playlist behaves the same at every door.
    func add(text: String) async -> Added {
        var result = Added()
        var links = YouTube.links(in: text)
        if links.isEmpty {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { links = [t.hasPrefix("http") ? t : "https://" + t] }
        }
        busy = links.count > 1 ? "Adding \(links.count) links…" : "Adding…"
        defer { busy = nil }
        for link in links {
            if YouTube.isBarePlaylist(link), let list = YouTube.playlistId(in: link) {
                let rows = await YouTubeClient.shared.playlist(list)
                result.fromPlaylist = !rows.isEmpty
                // Added last-first, so the playlist's own first video ends up on top.
                for row in rows.reversed() {
                    await addOne(YouTube.watchURL(for: row.id), hint: row.seconds, into: &result)
                }
                if rows.isEmpty { result.refused += 1 }
            } else {
                await addOne(link, hint: nil, into: &result)
            }
        }
        return result
    }

    private func addOne(_ link: String, hint: Int?, into result: inout Added) async {
        let id = YouTube.videoId(in: link)
        if let existing = library.items.first(where: { id != nil ? $0.videoId == id : $0.url == link }) {
            if existing.deletedAt != nil {
                stamp(existing.id) { $0.deletedAt = nil; $0.savedAt = Date() }
                result.added += 1
            } else {
                result.duplicates += 1
            }
            return
        }
        var v = Video(videoId: id, url: id.map(YouTube.watchURL) ?? link, title: "",
                      isShort: YouTube.isShortLink(link))
        if let id, !offline {
            let m = await YouTubeClient.shared.meta(for: id, hintSeconds: hint)
            // Every lookup failed: dead, private or mistyped. Refuse it rather
            // than park a blank card that has no picture, no length and no name.
            guard let title = m.title else { result.refused += 1; return }
            v.title = title
            v.channel = m.channel ?? ""
            v.seconds = m.seconds
        } else if id == nil, !offline {
            // Anything else with a link: an article, a podcast, a page. A page
            // that cannot be read is still kept — the link is the knowledge.
            if let m = await YouTubeClient.shared.page(link) { apply(m, to: &v) }
            if v.title.isEmpty { v.title = Page.host(of: link) ?? link }
        } else {
            v.title = link
        }
        commit { $0.items.insert(v, at: 0) }
        result.added += 1
        let saved = v
        Task { await Thumbs.fetchIfMissing(saved); thumbTick += 1 }
    }

    private func apply(_ m: Page.Meta, to v: inout Video) {
        v.kind = m.kind
        v.title = m.title ?? v.title
        v.channel = m.site ?? v.channel
        v.seconds = m.seconds ?? v.seconds
        v.imageURL = m.imageURL
        v.blurb = m.blurb ?? ""
    }

    /// Cards the share extension saved with only a link get their words now.
    func resolveBare() async {
        guard !offline else { return }
        for v in library.items where v.title.isEmpty && v.deletedAt == nil {
            guard let id = v.videoId else {
                let m = await YouTubeClient.shared.page(v.url)
                stamp(v.id) { item in
                    if let m { self.apply(m, to: &item) }
                    if item.title.isEmpty { item.title = Page.host(of: item.url) ?? item.url }
                }
                continue
            }
            let m = await YouTubeClient.shared.meta(for: id)
            stamp(v.id) {
                $0.title = m.title ?? $0.url
                $0.channel = m.channel ?? ""
                $0.seconds = m.seconds ?? $0.seconds
                if m.title == nil { $0.goneAt = Date() }
            }
        }
    }

    func fetchThumbs() async {
        guard !offline else { return }
        for item in library.live where !Thumbs.have(item.thumbKey) && item.thumbnailURL != nil {
            await Thumbs.fetchIfMissing(item)
            thumbTick += 1
        }
    }

    /// Re-reads one video from YouTube; one that has been taken down is
    /// flagged, never deleted.
    func check(_ v: Video) async {
        guard let id = v.videoId, !offline else { return }
        let m = await YouTubeClient.shared.meta(for: id)
        stamp(v.id) {
            $0.checkedAt = Date()
            if let t = m.title { $0.title = t; $0.goneAt = nil } else { $0.goneAt = Date() }
            if let c = m.channel { $0.channel = c }
            if let s = m.seconds { $0.seconds = s }
        }
        say(m.title == nil ? "That video seems to be gone" : "Checked — still there")
    }

    // MARK: The share extension's inbox

    /// Without iCloud the extension cannot reach the file, so it leaves links
    /// in the app group; they are taken in here the next time the app looks.
    func drainInbox() {
        guard let inbox = Store.inboxURL, let raw = try? String(contentsOf: inbox, encoding: .utf8) else { return }
        let links = raw.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        try? FileManager.default.removeItem(at: inbox)
        guard !links.isEmpty else { return }
        Task {
            let r = await add(text: links.joined(separator: "\n"))
            say(r.line)
        }
    }

    static var inboxURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("inbox.txt")
    }

    // MARK: What he does to a card

    func setWatched(_ v: Video, _ on: Bool) {
        stamp(v.id) { $0.watchedAt = on ? Date() : nil; if on { $0.answeredAt = Date() } }
        if on { say(v.doneWord, undo: { [weak self] in self?.setWatched(v, false) }) }
        else {
            // Undo puts back the day it was watched, not today.
            let was = v.watchedAt
            say(v.kind.isTimed ? "Unwatched — back on Watch" : "Unread — back on Watch",
                undo: { [weak self] in self?.stamp(v.id) { $0.watchedAt = was } })
        }
    }

    func keep(_ v: Video) { stamp(v.id) { $0.keptAt = Date() }; say("Kept") }

    func togglePin(_ v: Video) { stamp(v.id) { $0.pinnedAt = $0.pinnedAt == nil ? Date() : nil } }

    func toggleTogether(_ v: Video) { stamp(v.id) { $0.togetherAt = $0.togetherAt == nil ? Date() : nil } }

    /// The bin does not delete: it stamps, and Undo unstamps.
    func bin(_ v: Video) {
        stamp(v.id) { $0.deletedAt = Date() }
        say("Removed", undo: { [weak self] in self?.restore(v) })
    }

    func bin(_ vs: [Video]) {
        commit { lib in
            for v in vs { if let i = lib.items.firstIndex(where: { $0.id == v.id }) {
                lib.items[i].deletedAt = Date(); lib.items[i].modifiedAt = Date() } }
        }
        say("Removed \(vs.count)", undo: { [weak self] in vs.forEach { self?.restore($0) } })
    }

    func restore(_ v: Video) { stamp(v.id) { $0.deletedAt = nil } }

    func setNote(_ v: Video, _ note: String) { stamp(v.id) { $0.note = note.trimmingCharacters(in: .whitespacesAndNewlines) } }

    func setTags(_ v: Video, _ tags: [String]) { stamp(v.id) { $0.tags = YouTube.cleanTags(tags) } }

    func setSeconds(_ v: Video, _ seconds: Int?) { stamp(v.id) { $0.seconds = seconds } }

    // MARK: Knowledge — marks and the long note

    /// The card as it is NOW (the view may hold an older copy).
    func current(_ id: String) -> Video? { library.items.first { $0.id == id } }

    func addMark(to id: String, seconds: Int?, text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || seconds != nil else { return }
        stamp(id) { $0.marks.append(Mark(seconds: seconds, text: t)) }
    }

    func updateMark(in id: String, _ mark: Mark) {
        stamp(id) { item in
            if let i = item.marks.firstIndex(where: { $0.id == mark.id }) { item.marks[i] = mark }
        }
    }

    func removeMark(from id: String, _ mark: Mark) {
        stamp(id) { $0.marks.removeAll { $0.id == mark.id } }
        say("Mark removed", undo: { [weak self] in
            self?.stamp(id) { $0.marks.append(mark) }
        })
    }

    // MARK: In and out

    /// The last Obsidian export: what happened, or why it did not.
    @Published var obsidianReport: ObsidianShelf.Report?
    @Published var obsidianTrouble: String?

    func exportToObsidian(only card: Video? = nil) {
        obsidianTrouble = nil
        do {
            let r = try ObsidianShelf.export(library, only: card)
            obsidianReport = r
            say(card == nil ? r.line : (r.written > 0 ? "Sent to Obsidian" : "Already in Obsidian"))
        } catch {
            obsidianReport = nil
            obsidianTrouble = error.localizedDescription
            say(error.localizedDescription)
        }
    }

    func spreadsheet() -> Data { Data(Spreadsheet.csv(library).utf8) }

    // MARK: Learning more

    /// Summary, key points and questions from what was said, on this device.
    func makeDigest(_ v: Video) {
        digestTrouble[v.id] = nil
        guard let vid = v.videoId, let t = transcripts[vid], !t.isEmpty else {
            digestTrouble[v.id] = "A summary is made from what was said, and this one has no subtitles yet."
            return
        }
        guard Reading.wordCount(t.lines) >= Reading.fewestWords else {
            digestTrouble[v.id] = "Too little is said in this video for a summary worth reading."
            return
        }
        let ready = Summariser.readiness
        guard ready == .ready else { digestTrouble[v.id] = ready.why; return }
        guard digesting[v.id] == nil else { return }
        digesting[v.id] = "Starting…"
        let id = v.id, title = v.title
        Task { @MainActor in
            do {
                let d = try await Summariser.digest(t, title: title) { [weak self] step in self?.digesting[id] = step }
                stamp(id) { $0.digest = d }
                say("Summary ready")
            } catch {
                digestTrouble[id] = error.localizedDescription
            }
            digesting[id] = nil
        }
    }

    /// Review: "I remember" moves the mark to the next, longer gap; "Again"
    /// brings it back tomorrow.
    func review(_ due: Review.Due, remembered: Bool) {
        stamp(due.item.id) { v in
            guard let i = v.marks.firstIndex(where: { $0.id == due.mark.id }) else { return }
            v.marks[i] = remembered ? Review.remembered(v.marks[i]) : Review.again(v.marks[i])
        }
    }

    // MARK: Connecting

    /// "Link to…": the link lives on the card it was made from; the other card
    /// learns about it by looking (see `Connections.all`).
    func link(_ from: String, to other: String) {
        guard from != other, current(from)?.links.contains(other) == false else { return }
        stamp(from) { $0.links.append(other) }
        say("Linked")
    }

    func unlink(_ from: String, _ other: String) {
        guard let i = current(from)?.links.firstIndex(of: other) else { return }
        stamp(from) { $0.links.removeAll { $0 == other } }
        say("Link removed", undo: { [weak self] in
            self?.stamp(from) { v in if !v.links.contains(other) { v.links.insert(other, at: min(i, v.links.count)) } }
        })
    }

    /// Written as he types would be a file write per letter — the page calls
    /// this when he pauses, and when it closes.
    func setBody(_ id: String, _ body: String) {
        guard current(id)?.body != body else { return }
        stamp(id) { $0.body = body }
    }

    /// He opened it. The card asks about it when he comes back.
    func started(_ v: Video) {
        guard v.isOpen else { return }
        stamp(v.id) { $0.startedAt = Date(); $0.answeredAt = nil }
    }

    func answer(_ v: Video, finished: Bool) {
        if finished { setWatched(v, true) } else { stamp(v.id) { $0.answeredAt = Date() } }
    }

    // MARK: Import & export

    /// The old app's watchlater.json — every card, kept as it was. A card
    /// already here is left alone.
    func importOld(_ data: Data) -> Int {
        guard let old = try? JSONDecoder.watchLater.decode(Library.self, from: data) else { return -1 }
        var n = 0
        commit { lib in
            for v in old.items where v.deletedAt == nil {
                if lib.items.contains(where: { $0.id == v.id || ($0.videoId != nil && $0.videoId == v.videoId) }) { continue }
                lib.items.append(v)
                n += 1
            }
            lib.items.sort { $0.savedAt > $1.savedAt }
        }
        Task { await fetchThumbs() }
        return n
    }

    func exportData() -> Data {
        (try? JSONEncoder.watchLater.encode(library)) ?? Data()
    }

    // MARK: Saying things

    func say(_ text: String, undo: (() -> Void)? = nil) {
        toast = Toast(text: text, undo: undo)
        toastWork?.cancel()
        toastWork = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}

extension ISO8601DateFormatter {
    static let day: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()
}
