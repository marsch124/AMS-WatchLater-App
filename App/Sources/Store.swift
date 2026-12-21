import Foundation
import Network
import SwiftUI
import WatchLaterCore
#if os(iOS)
import UIKit
#endif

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
    /// 0.11 Read later: offline copies of articles and how far he has read
    /// each — one small file per card, beside the list, never inside it.
    let readingShelf: ReadingShelf
    /// How far each article has been read (0 … 1), by card id.
    @Published private(set) var readAt: [String: Double] = [:]
    /// When he was last at that place — of two devices, the later place wins.
    private(set) var readStamp: [String: Date] = [:]
    /// Where each mark made while reading was made, by card id and mark id —
    /// kept beside the list too, so an older app cannot lose them (finding 4).
    private var markPlaces: [String: [String: Double]] = [:]
    /// Site-only cards looked at again this launch (finding 13).
    private var rechecked: Set<String> = []
    /// Reading files are written here, one after another, never on the main
    /// thread — a file only in iCloud must not freeze the app.
    private let readingQueue = ReadingShelf.queue
    /// Places and mark places that could not be written yet (their file was
    /// only in iCloud): written, merged, at the next look at the shelf.
    private var pendingPlaces: [String: ReadingPosition] = [:]
    private var pendingMarks: [String: [String: Double]] = [:]
    /// Ids whose pending place / mark places are already queued, so a second
    /// look at the shelf does not queue them again (round 4, finding B).
    private var placesInFlight: Set<String> = []
    private var marksInFlight: Set<String> = []
    /// Each place or mark-place file's date at the last look, so unchanged files are skipped.
    private var shelfDates: [String: Date] = [:]
    private var scanning = false
    /// 0.12 Short reads: each copy's word count, by card id — kept on this
    /// device with its file's date, so a row never opens a copy to draw.
    @Published private(set) var readWords: [String: Int] = [:]
    private var wordDates: [String: Date] = [:]
    private var wordScanning = false
    /// A look at the words was asked for while one ran: one more follows.
    private var wordRescan = false
    /// When each copy was written here, so a look that began earlier does not undo it.
    private var wordsWritten: [String: Date] = [:]
    /// Cards saved on this device — by card id or by link (the share sheet
    /// knows only the link) — with when. Their copy is made at once; other
    /// cards wait 10 min. Kept in UserDefaults for a day, so a quit loses none.
    private var savedHere: [String: Date] = [:]
    /// The connection: any at all, and one that is not mobile data or Low Data Mode.
    @Published private(set) var online = true
    @Published private(set) var cheapNetwork = true
    private var network: NWPathMonitor?
    /// iCloud has listed the reading copies (a new phone waits for that).
    private var cloudListed = false
    private var readingQuery: NSMetadataQuery?
    /// The maker's first fetch waits 2 minutes after launch, so copies the
    /// other device made can arrive first (an update from 0.11 included).
    private let launchedAt = Date()
    static let makerStartDelay: TimeInterval = 120
    /// 0.12 Copy at save: the copy being made for a card — the page opening
    /// and the background maker share it, so there is never a second one.
    private var copyJobs: [String: Task<CopyResult, Never>] = [:]
    /// Which of those fetches are the maker's, Wi-Fi only.
    private var wifiOnlyJobs: Set<String> = []
    /// Tries that did not work, kept on this device only (never in the list).
    /// Published: "no clean text" changes the Read heading's minutes.
    @Published private var copyTries: [String: CopyTry] = [:]
    /// Copies that are in iCloud but not on this device yet.
    @Published private var copiesInCloud: Set<String> = []
    private var makerRunning = false
    private var makerWake: Task<Void, Never>?
    /// The end of the 2-minute start wait: its own wake, never cancelled by the maker.
    private var startWake: Task<Void, Never>?
    /// While copies are still coming from iCloud: a look every 30 s, until none is left.
    private var cloudRecheck: Task<Void, Never>?
    /// Read cards already seen, so only a new one wakes the maker.
    private var seenReadIDs: Set<String> = []
    /// The app is in front; the maker stops when it is not.
    private(set) var appActive = true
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
        readingShelf = ReadingShelf(folder: home.appendingPathComponent("Reading", isDirectory: true))
        syncPlace = home.path.contains("Mobile Documents") ? "iCloud Drive" : "This device"
        // A UI test exports into a throwaway vault inside the test's own folder.
        if isTestRun { ObsidianShelf.testVault = home.appendingPathComponent("Vault", isDirectory: true) }
        if isTestRun, args.contains("-seed") {
            file.write(Store.seed(), version: Guide.appVersion)
            transcriptShelf.write(Store.seedTranscript())
            Store.seedReading().forEach { readingShelf.write($0) }
            readingShelf.setPosition("seed-walk", 0.4)
            readingShelf.setPosition("seed-bread", 0.75)
            readingShelf.setMarkPlace("seed-article", mark: "seed-mark-sleep", at: 0.35)
        }
        // A test run may open on a tab and a card ("-openTab read -openItem
        // seed-article") — how the pictures for How it works are taken.
        if isTestRun, let i = args.firstIndex(of: "-openItem"), i + 1 < args.count { launchOpen = args[i + 1] }
        if !isTestRun { loadCopyMemory() }
        // Without iCloud there is no listing to wait for.
        cloudListed = isTestRun || syncPlace != "iCloud Drive"
        if !offline { watchNetwork() }
        reload()
        // -scratch only: "-scratchAdd <link>" saves a link at launch, so a real
        // video can be tried in a throwaway list without tapping through Add.
        if args.contains("-scratch"), let i = args.firstIndex(of: "-scratchAdd"), i + 1 < args.count {
            let link = args[i + 1]
            Task { let r = await self.add(text: link); self.say(r.line); self.lookForTranscripts() }
        }
        adoptLocalListIfCloudIsEmpty()
        backUpDaily()
        // Old copies kept aside by "Make a new copy" last only until the next launch.
        let shelf = readingShelf
        readingQueue.async { shelf.dropAllSpares() }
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
        take(file.write(local, version: Guide.appVersion))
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
        article.marks = [Mark(id: "seed-mark-sleep", seconds: nil, text: "Deep sleep is when the day is filed away", at: 0.35)]
        func read(_ id: String, _ title: String, _ site: String, _ minutes: Int, daysAgo: Double,
                  kind: ItemKind = .article) -> Video {
            var x = Video(videoId: nil, url: "https://example.com/\(id)", title: title, channel: site,
                          seconds: minutes * 60, savedAt: Date().addingTimeInterval(-daysAgo * 86_400), kind: kind)
            x.id = "seed-\(id)"
            return x
        }
        return Library(items: [
            v("seedfour000", "Four minutes on knots", "Rope Club", 4 * 60, daysAgo: 0),
            read("walk", "The quiet power of a morning walk", "Field Notes", 6, daysAgo: 0.5),
            fifteen,
            article,
            read("bread", "How bread rises: a short guide to yeast", "Kitchen Letters", 11, daysAgo: 3),
            read("cabin", "A cabin at the edge of the map", "Long Reads Weekly", 14, daysAgo: 4, kind: .page),
            fifty,
            lecture,
        ])
    }

    // MARK: Test runs: where to start

    static var launchTab: AppTab {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uiTesting") || args.contains("-scratch"),
              let i = args.firstIndex(of: "-openTab"), i + 1 < args.count else { return .watch }
        return AppTab(rawValue: args[i + 1]) ?? .watch
    }

    /// A card to open once at launch (test runs only); taken by the tab that shows it.
    private var launchOpen: String?
    func takeLaunchOpen() -> String? { defer { launchOpen = nil }; return launchOpen }

    // MARK: Read later

    /// The clean copy of an article: the one on file (fetched from iCloud
    /// first when the other device made it), or a fresh one made from the page.
    /// The page and the making together never take more than 15 seconds, and
    /// it always says why when there is nothing to show. `fresh`: "Make a new
    /// copy" — the page is read again and its copy replaces the old one.
    func loadReading(_ v: Video, fresh: Bool = false, began: Date = Date(),
                     step: @MainActor (String) -> Void = { _ in }) async -> ReadingLoad {
        let shelf = readingShelf
        // The whole wait — his place, the copy from iCloud, the page — stays
        // within about 15 seconds.
        let deadline = began.addingTimeInterval(15)
        if !fresh {
            if let c = shelf.read(v.id) { return .ready(c) }
            // Made on the other device and not here yet: wait for it rather
            // than make a second one (finding 3).
            if shelf.copyState(v.id) == .inCloud {
                step(ReadingLoad.fromCloud)
                if let c = await shelf.fetchCopy(v.id, seconds: 4) { return .ready(c) }
            }
        }
        if offline { return .trouble("There is no offline copy of this page yet, and no connection to make one.") }
        // The page was closed meanwhile: no 15 seconds of fetching for nothing.
        if Task.isCancelled { return .trouble("Closed before the copy was made.") }
        step(fresh ? "Making a new copy of the page…" : ReadingLoad.making)
        switch await makeCopy(v, fresh: fresh, seconds: max(8, deadline.timeIntervalSinceNow),
                              replacingUnreadable: true, wifiOnly: false) {
        case .noPage:
            return .trouble("The page did not load — no connection, or it took longer than 15 seconds.")
        case .noText:
            return .trouble("This page has no clean text to show — it may be behind a paywall, or built only with scripts.")
        case .made(let copy, _):
            setTry(v.id, nil)
            return .ready(copy)
        }
    }

    enum Made: Sendable { case noPage, noText, copy(ReadingCopy) }
    enum CopyResult: Sendable { case made(ReadingCopy, wrote: Bool), noPage, noText }

    /// THE way a copy is made — opening a card and the background maker both
    /// come here. While a copy (not a "Make a new copy") is being made for a
    /// card, a second such ask waits for the same fetch and write instead of
    /// starting its own. `fresh` ("Make a new copy") always fetches and
    /// replaces the copy. Otherwise a copy is written only where there is no
    /// copy file: `replacingUnreadable` (opening the card) may also replace a
    /// file that does not read; the background maker never does.
    /// `wifiOnly`: the background maker's fetches stay off mobile data and Low Data Mode.
    private func makeCopy(_ v: Video, fresh: Bool, seconds: Double, replacingUnreadable: Bool,
                          wifiOnly: Bool) async -> CopyResult {
        if !fresh, let job = copyJobs[v.id] {
            let joinedWifiOnly = wifiOnlyJobs.contains(v.id)
            let r = await job.value
            // The background try was Wi-Fi only; opening the card may use any network.
            guard case .noPage = r, joinedWifiOnly, !wifiOnly else { return r }
            if let again = copyJobs[v.id], !wifiOnlyJobs.contains(v.id) { return await again.value }
        }
        let url = v.url, title = v.title, id = v.id
        let job = Task<CopyResult, Never> { [weak self] in
            // Fetching, cleaning and counting the words all happen off the main thread.
            let made: Made? = await Store.within(seconds) {
                guard let html = await YouTubeClient.shared.html(url, wifiOnly: wifiOnly) else { return Made.noPage }
                guard let blocks = Readability.extract(html, title: title) else { return Made.noText }
                return Made.copy(ReadingCopy(id: id, url: url, blocks: blocks))
            }
            switch made {
            case nil, .noPage?: return .noPage
            case .noText?: return .noText
            case .copy(let copy)?:
                let wrote = await self?.writeCopy(copy, replacing: fresh, replacingUnreadable: replacingUnreadable) ?? false
                return .made(copy, wrote: wrote)
            }
        }
        if !fresh {
            copyJobs[id] = job
            if wifiOnly { wifiOnlyJobs.insert(id) } else { wifiOnlyJobs.remove(id) }
        }
        let result = await job.value
        if !fresh, copyJobs[id] == job { copyJobs[id] = nil; wifiOnlyJobs.remove(id) }
        return result
    }

    /// Writes a copy on the reading queue — on the iPhone inside background
    /// time, so a copy finished as the app leaves is still written — and
    /// notes its word count. Answers whether it was written. `replacing`:
    /// only "Make a new copy" and its Undo write over a copy that is there.
    @discardableResult
    private func writeCopy(_ copy: ReadingCopy, replacing: Bool, replacingUnreadable: Bool = false) async -> Bool {
        let shelf = readingShelf
        let end = Store.backgroundTime("Reading copy")
        let (wrote, date): (Bool, Date?) = await withCheckedContinuation { cont in
            readingQueue.async {
                let ok = replacing ? shelf.write(copy) : shelf.writeIfMissing(copy, replacingUnreadable: replacingUnreadable)
                cont.resume(returning: (ok, ok ? shelf.copyDate(copy.id) : nil))
            }
        }
        end()
        guard wrote else { return false }
        readWords[copy.id] = copy.words
        wordDates[copy.id] = date
        wordsWritten[copy.id] = Date()
        saveWordIndex()
        return true
    }

    /// Asks the iPhone for time to finish in the background; call the answer when done.
    static func backgroundTime(_ name: String) -> () -> Void {
        #if os(iOS)
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: name) {
            UIApplication.shared.endBackgroundTask(task); task = .invalid
        }
        return { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        #else
        return {}
        #endif
    }

    // MARK: 0.12 Copies made at save time

    /// The app came to the front or left it (the iPhone's scene phase; on the
    /// Mac, the app becoming active or not). Leaving stops the maker; the copy
    /// being written is finished in background time (see `writeCopy`).
    func setActive(_ active: Bool) {
        appActive = active
        if active { makeMissingCopies(); refreshReadWords() } else {
            makerWake?.cancel(); makerWake = nil
            startWake?.cancel(); startWake = nil
            cloudRecheck?.cancel(); cloudRecheck = nil
        }
    }

    /// Watches the connection: the maker runs only on a connection that is
    /// neither mobile data nor Low Data Mode, and wakes when one comes back.
    private func watchNetwork() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            let cheap = up && !path.isExpensive && !path.isConstrained
            DispatchQueue.main.async {
                guard let self else { return }
                let was = self.cheapNetwork
                self.online = up
                self.cheapNetwork = cheap
                if cheap && !was { self.makeMissingCopies() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "watchlater.network"))
        network = monitor
    }

    /// Every card on the Read tab without a clean copy gets one, one at a
    /// time, off the main thread — through the same path as opening it.
    func makeMissingCopies() {
        guard !offline, appActive, cheapNetwork, cloudListed, !makerRunning else { return }
        // The first 2 minutes after launch: the other device's copies arrive
        // first — only a card saved on this device is made at once.
        let start = launchedAt.addingTimeInterval(Store.makerStartDelay)
        if Date() < start {
            if startWake == nil {
                startWake = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(1, start.timeIntervalSinceNow) * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    self?.startWake = nil
                    self?.makeMissingCopies()
                }
            }
            // A card saved here with no copy file and a try that is due may go
            // now (a few cards at most: saved here within a day).
            let now = Date(), shelf = readingShelf
            guard library.reading.live.contains(where: {
                $0.isOpen && isSavedHere($0) && CopyRetry.isDue(copyTries[$0.id], now: now) && shelf.copyState($0.id) == .none
            }) else { return }
        }
        makerRunning = true
        makerWake?.cancel(); makerWake = nil
        Task { [weak self] in await self?.runMaker() }
    }

    /// Saved on this device (Add, the share sheet here): its copy is made at once.
    private func isSavedHere(_ v: Video) -> Bool {
        savedHere[v.id] != nil || savedHere[v.url] != nil
    }

    private func noteSavedHere(_ key: String) {
        savedHere[key] = Date()
        saveSavedHere()
    }

    private static let savedHereKey = "wl-saved-here"

    private func saveSavedHere() {
        guard !isTestRun else { return }
        let dayAgo = Date().addingTimeInterval(-86_400)
        savedHere = savedHere.filter { $0.value > dayAgo }
        UserDefaults.standard.set(savedHere.mapValues(\.timeIntervalSinceReferenceDate), forKey: Store.savedHereKey)
    }

    private func runMaker() async {
        defer { makerRunning = false; wakeMakerLater() }
        let shelf = readingShelf
        var looked: Set<String> = []
        while appActive && cheapNetwork {
            let now = Date()
            // Looked at again each turn: a card saved meanwhile is found too.
            guard let v = library.reading.live.first(where: {
                $0.isOpen && !looked.contains($0.id) && CopyRetry.isDue(copyTries[$0.id], now: now)
                    && CopyRetry.mayMake(savedAt: $0.savedAt, savedHere: isSavedHere($0), now: now)
                    && (isSavedHere($0) || now >= launchedAt.addingTimeInterval(Store.makerStartDelay))
            }) else { return }
            looked.insert(v.id)
            let id = v.id
            // A copy file there (readable or not), or on its way from iCloud: never a second copy.
            let state = await Task.detached(priority: .utility) { shelf.copyState(id) }.value
            // A copy is there: nothing to try again, ever.
            if state != .none { if copyTries[id] != nil { setTry(id, nil); saveCopyTries() }; continue }
            guard appActive else { continue }
            let result = await makeCopy(v, fresh: false, seconds: 15, replacingUnreadable: false, wifiOnly: true)
            // Offline, or sent away mid-fetch: not the page's fault, so not counted.
            let interrupted = !appActive
            switch result {
            case .made(_, let wrote):
                if wrote { setTry(id, nil); break }
                // Not written: a copy came in meanwhile (fine), or the disk said
                // no — only that is counted, so it is not tried again at once.
                let now = await Task.detached(priority: .utility) { shelf.copyState(id) }.value
                setTry(id, now != .none ? nil : CopyRetry.record(.noPage, online: true, interrupted: false, now: Date()))
            case .noPage:
                setTry(id, CopyRetry.record(.noPage, online: cheapNetwork, interrupted: interrupted, now: Date()) ?? copyTries[id])
            case .noText:
                setTry(id, CopyRetry.record(.noText, online: cheapNetwork, interrupted: interrupted, now: Date()) ?? copyTries[id])
            }
            saveCopyTries()
            // A breath between pages.
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    /// While the app is in front, the maker wakes when the next failed card
    /// may be tried again, or when the 10 minutes for a card saved on the
    /// other device are over.
    private func wakeMakerLater() {
        guard appActive, !offline else { return }
        let now = Date()
        // Only cards still without a copy, and only for a moment still to come
        // — never a wake every minute for nothing.
        let open = library.reading.live.filter { $0.isOpen && readWords[$0.id] == nil }
        let ids = Set(open.map(\.id))
        var due = CopyRetry.nextDue(copyTries.filter { ids.contains($0.key) })
        for v in open where !isSavedHere(v) {
            let t = v.savedAt.addingTimeInterval(CopyRetry.otherDeviceWait)
            if t > now { due = min(due ?? t, t) }
        }
        guard let due, due > now else { return }
        wake(at: due)
    }

    private func wake(at due: Date) {
        let wait = max(60, due.timeIntervalSinceNow)
        makerWake?.cancel()
        makerWake = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.makeMissingCopies()
        }
    }

    /// Why "5 min or less" is empty, in one sentence.
    /// Cards whose page has no clean text (tried here): they never get a copy.
    var noCopyPossible: Set<String> { Set(copyTries.filter { $0.value.outcome == .noText }.keys) }

    /// Assigns a try only when it really changes (it is published).
    private func setTry(_ id: String, _ t: CopyTry?) {
        if copyTries[id] != t { copyTries[id] = t }
    }

    func shortEmptyReason(_ cards: [Video]) -> String {
        let waiting = cards.contains { readWords[$0.id] == nil && copyTries[$0.id]?.outcome != .noText }
        guard waiting else { return "No reads of 5 minutes or less" }
        if !online { return "Copies are made when you are online" }
        if cards.contains(where: { readWords[$0.id] == nil && copiesInCloud.contains($0.id) }) {
            return "Some copies are still coming from iCloud"
        }
        if !cheapNetwork { return "Copies are made on Wi-Fi" }
        return "No short reads yet — copies are still being made"
    }

    /// The share extension on this device notes each link it saved
    /// (`saved-here.txt` in the app group): those cards count as saved here.
    /// Read and emptied in one coordinated write, as the extension writes it.
    private func takeSavedHere() {
        guard let f = Store.savedHereURL, FileManager.default.fileExists(atPath: f.path) else { return }
        var raw = ""
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: f, options: .forDeleting, error: &err) { u in
            raw = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
            try? FileManager.default.removeItem(at: u)
        }
        let links = raw.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        guard !links.isEmpty else { return }
        for l in links { savedHere[l] = Date() }
        saveSavedHere()
    }

    static var savedHereURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("saved-here.txt")
    }

    // MARK: 0.12 Word counts

    /// Counts the copies not counted yet (or changed since), off the main
    /// thread — a copy made by 0.11 carries no count and is counted here once.
    /// Asked again while a look is running: one more look follows it.
    func refreshReadWords() {
        guard !wordScanning else { wordRescan = true; return }
        wordScanning = true
        let began = Date()
        let ids = library.reading.live.map(\.id), known = wordDates, shelf = readingShelf
        Task.detached(priority: .utility) { [weak self] in
            var found: [String: WordLook] = [:]
            for id in ids { found[id] = shelf.wordLook(id, knownDate: known[id]) }
            await MainActor.run { self?.takeWords(found, began: began) }
        }
    }

    private func takeWords(_ found: [String: WordLook], began: Date) {
        wordScanning = false
        var changed = false
        var inCloud = copiesInCloud
        for (id, look) in found {
            // Written here while the look ran: what was just written stands.
            if let w = wordsWritten[id], w >= began { continue }
            switch look {
            case .none:
                inCloud.remove(id)
                if readWords[id] != nil || wordDates[id] != nil { readWords[id] = nil; wordDates[id] = nil; changed = true }
            case .inCloud: inCloud.insert(id)
            case .unchanged: inCloud.remove(id)
            case .counted(let w, let d):
                inCloud.remove(id)
                if readWords[id] != w { readWords[id] = w }
                wordDates[id] = d; changed = true
            }
        }
        if inCloud != copiesInCloud { copiesInCloud = inCloud }
        if changed { saveWordIndex() }
        if wordRescan { wordRescan = false; refreshReadWords() }
        recheckCloudLater()
    }

    /// Copies still coming from iCloud: look again in 30 s, while the app is
    /// in front, until none is left — so "still coming from iCloud" clears.
    private func recheckCloudLater() {
        guard appActive, !copiesInCloud.isEmpty, cloudRecheck == nil else { return }
        cloudRecheck = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.cloudRecheck = nil
            guard self.appActive, !self.copiesInCloud.isEmpty else { return }
            self.refreshReadWords()
        }
    }

    private static let wordsKey = "wl-read-words"
    private static let triesKey = "wl-copy-tries"

    /// This device's own memory: word counts with their file dates, and failed tries.
    private func loadCopyMemory() {
        let d = UserDefaults.standard
        if let raw = d.dictionary(forKey: Store.wordsKey) as? [String: [Double]] {
            for (id, pair) in raw where pair.count == 2 {
                readWords[id] = Int(pair[0]); wordDates[id] = Date(timeIntervalSinceReferenceDate: pair[1])
            }
        }
        if let raw = d.dictionary(forKey: Store.savedHereKey) as? [String: Double] {
            savedHere = raw.mapValues { Date(timeIntervalSinceReferenceDate: $0) }.filter { $0.value > Date().addingTimeInterval(-86_400) }
        }
        if let data = d.data(forKey: Store.triesKey),
           let t = try? JSONDecoder().decode([String: CopyTry].self, from: data) { copyTries = t }
    }

    private func saveWordIndex() {
        guard !isTestRun else { return }
        let ids = Set(library.items.map(\.id))
        var raw: [String: [Double]] = [:]
        for (id, w) in readWords where ids.contains(id) {
            if let date = wordDates[id] { raw[id] = [Double(w), date.timeIntervalSinceReferenceDate] }
        }
        UserDefaults.standard.set(raw, forKey: Store.wordsKey)
    }

    private func saveCopyTries() {
        guard !isTestRun else { return }
        let ids = Set(library.items.map(\.id))
        let kept = copyTries.filter { ids.contains($0.key) }
        if let data = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(data, forKey: Store.triesKey) }
    }

    /// The place to open at, keeping whichever is later (finding 2). Waits
    /// (at most 2 s) only when his place is in iCloud but not on this device.
    func refreshReadingPosition(_ id: String, step: @MainActor (String) -> Void = { _ in }) async {
        let shelf = readingShelf
        if shelf.positionNeedsCloud(id) { step(ReadingLoad.placeFromCloud) }
        guard let p = await shelf.freshPosition(id) else { return }
        adoptPosition(id, p)
    }

    /// "Make a new copy": the old copy is kept aside until the next launch, so
    /// the toast's Undo can put it back.
    func keepSpareCopy(_ c: ReadingCopy) { let shelf = readingShelf; readingQueue.async { shelf.keepSpare(c) } }
    func dropSpareCopy(_ id: String) { let shelf = readingShelf; readingQueue.async { shelf.dropSpare(id) } }
    /// Undo of "Make a new copy". Answers whether the old copy is back on
    /// disk; only then does the spare go.
    func restoreCopy(_ c: ReadingCopy) async -> Bool {
        guard await writeCopy(c, replacing: true) else { return false }
        let shelf = readingShelf
        readingQueue.async { shelf.dropSpare(c.id) }
        return true
    }

    private func adoptPosition(_ id: String, _ p: ReadingPosition) {
        if let mine = readStamp[id], mine >= p.savedAt { return }
        readAt[id] = p.at
        readStamp[id] = p.savedAt
    }

    /// Kept when he moved: `savedAt` is when he was there. A place older than
    /// one already known — here or on file — never covers it.
    func setReadingPosition(_ id: String, _ at: Double, savedAt: Date) {
        let a = min(max(at, 0), 1)
        guard abs((readAt[id] ?? -1) - a) > 0.004 else { return }
        if let known = readStamp[id], known > savedAt { return }
        readAt[id] = a
        readStamp[id] = savedAt
        writePlace(id, ReadingPosition(at: a, savedAt: savedAt))
    }

    private func writePlace(_ id: String, _ mine: ReadingPosition) {
        let shelf = readingShelf
        placesInFlight.insert(id)
        readingQueue.async { [weak self] in
            let onFile = shelf.setPosition(id, mine)
            Task { @MainActor in
                guard let self else { return }
                self.placesInFlight.remove(id)
                // Only in iCloud and not here in time: keep it for the next look.
                guard let onFile else { self.pendingPlaces[id] = mine; return }
                if self.pendingPlaces[id] == mine { self.pendingPlaces[id] = nil }
                // The file held a later place (the other device): that one stands.
                if onFile != mine { self.adoptPosition(id, onFile) }
            }
        }
    }

    private func writeMarkPlaces(_ id: String, _ places: [String: Double]) {
        let shelf = readingShelf
        marksInFlight.insert(id)
        readingQueue.async { [weak self] in
            let ok = shelf.setMarkPlaces(id, places)
            Task { @MainActor in
                guard let self else { return }
                self.marksInFlight.remove(id)
                if ok {
                    for k in places.keys { self.pendingMarks[id]?[k] = nil }
                    if self.pendingMarks[id]?.isEmpty == true { self.pendingMarks[id] = nil }
                } else {
                    self.pendingMarks[id, default: [:]].merge(places) { _, new in new }
                }
            }
        }
    }

    /// Waits for the reading files waiting to be written — the app is going to
    /// the background or quitting (round 3, finding 3). On the iPhone the queue
    /// drains inside background time; on the Mac it is waited for only at quit,
    /// and never longer than 1.5 s, so an offline iCloud file cannot freeze the
    /// window (round 4, finding A).
    func flushReadingFiles(atQuit: Bool = false) {
        #if os(iOS)
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Reading place") {
            UIApplication.shared.endBackgroundTask(task); task = .invalid
        }
        readingQueue.async {
            DispatchQueue.main.async { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        }
        #else
        guard atQuit else { return }
        let done = DispatchGroup()
        done.enter()
        readingQueue.async { done.leave() }
        _ = done.wait(timeout: .now() + 1.5)
        #endif
    }

    /// Every changed place and mark-place file, read off the main thread and
    /// taken in on it — the Read tab calls it when it shows, so a place from
    /// the other device shows in the progress line. Unchanged files are skipped.
    func refreshReadingPositions() {
        guard !scanning else { return }
        scanning = true
        let shelf = readingShelf, known = shelfDates
        Task.detached(priority: .utility) { [weak self] in
            let found = shelf.scan(known: known)
            await MainActor.run { self?.takeScan(found) }
        }
    }

    private func takeScan(_ s: ShelfScan) {
        scanning = false
        shelfDates = s.dates
        // What could not be written last time, merged in now.
        for (id, p) in pendingPlaces where !placesInFlight.contains(id) { writePlace(id, p) }
        for (id, m) in pendingMarks where !marksInFlight.contains(id) { writeMarkPlaces(id, m) }
        for (id, p) in s.positions { adoptPosition(id, p) }
        guard !s.marks.isEmpty else { return }
        for (id, m) in s.marks { markPlaces[id, default: [:]].merge(m) { mine, _ in mine } }
        let patched = library.withPlaces(markPlaces)
        if patched != library { library = patched }
    }

    /// The first of: the work's answer, or nil after `seconds`. The work runs
    /// off the main thread, and the wait ends on time even when it does not.
    nonisolated static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
        let gate = Gate()
        return await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let timer = Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if gate.open() { cont.resume(returning: nil) }
            }
            let job = Task.detached(priority: .userInitiated) {
                let r = await work()
                if gate.open() { timer.cancel(); cont.resume(returning: r) }
            }
            Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                job.cancel()
            }
        }
    }

    /// Opens once: the first of the work and the clock to arrive answers.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func open() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }

    // MARK: The list, as it comes in

    /// Every new state of the list comes through here: places of marks made
    /// while reading are put back, and a card that is finally gone (its
    /// tombstone expired) takes its reading files with it (finding 14).
    private func take(_ new: Library) {
        // Only cards whose 30-day Undo time is over, and never on an empty
        // list (a list that could not be read comes back empty).
        let cutoff = Date().addingTimeInterval(-Double(Library.tombstoneDays) * 86_400)
        let expired = Set(library.items.filter { ($0.deletedAt ?? .distantFuture) < cutoff }.map(\.id))
        let gone = new.items.isEmpty ? [] : expired.subtracting(new.items.map(\.id))
        library = new.withPlaces(markPlaces)
        // A Read card not seen before (saved here, by the share sheet, or on
        // the other device): its copy is made in the background (0.12).
        let readIDs = Set(library.reading.live.filter(\.isOpen).map(\.id))
        if !readIDs.isSubset(of: seenReadIDs) {
            seenReadIDs.formUnion(readIDs)
            makeMissingCopies()
            refreshReadWords()
        }
        guard !gone.isEmpty else { return }
        for id in gone { readAt[id] = nil; readStamp[id] = nil; markPlaces[id] = nil; readWords[id] = nil; wordDates[id] = nil; setTry(id, nil) }
        let shelf = readingShelf
        readingQueue.async { gone.forEach(shelf.remove) }
    }

    // MARK: Load & save

    func reload() {
        takeSavedHere()
        take(file.read())
        transcripts = transcriptShelf.all()
        refreshReadingPositions()
        refreshReadWords()
        makeMissingCopies()
        drainInbox()
        Task { await resolveBare(); await fetchThumbs(); await recheckSiteOnly() }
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
        take(file.write(lib, version: Guide.appVersion))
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
        watchReadingFolder()
    }

    /// 0.12: a new phone makes no copy before iCloud has listed the reading
    /// copies — at once when the listing holds a copy file (`<id>.json`, not a
    /// place or mark-place file), else 30 s after the first listing. Then the
    /// query stops.
    private func watchReadingFolder() {
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K LIKE %@", NSMetadataItemPathKey, "*/Reading/*")
        let look: (Bool) -> Void = { [weak self] first in
            Task { @MainActor in
                guard let self, !self.cloudListed else { return }
                if Store.listsACopy(q) {
                    self.listed()
                } else if first {
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    if !self.cloudListed { self.listed() }
                }
            }
        }
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { _ in look(true) }
        NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: q, queue: .main) { _ in look(false) }
        q.start()
        readingQuery = q
    }

    private func listed() {
        cloudListed = true
        readingQuery?.stop()
        readingQuery = nil
        makeMissingCopies()
    }

    /// Does the listing hold a copy file — `<id>.json`, not `.pos.json`, `.marks.json` or `.prev.json`?
    private static func listsACopy(_ q: NSMetadataQuery) -> Bool {
        q.disableUpdates(); defer { q.enableUpdates() }
        for i in 0..<q.resultCount {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let name = item.value(forAttribute: NSMetadataItemFSNameKey) as? String else { continue }
            if name.hasSuffix(".json"), !name.hasSuffix(".pos.json"), !name.hasSuffix(".marks.json"),
               !name.hasSuffix(".prev.json") { return true }
        }
        return false
    }

    private func cloudFileChanged() {
        // A file another device wrote may only be a placeholder here yet.
        try? FileManager.default.startDownloadingUbiquitousItem(at: file.url)
        let fresh = file.read()
        if fresh.withPlaces(markPlaces) != library {
            take(fresh)
            Task { await resolveBare(); await fetchThumbs(); await recheckSiteOnly() }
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
                noteSavedHere(existing.id)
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
        noteSavedHere(v.id)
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

    /// A page saved while it could not be read keeps only the site's name as
    /// its title and "page" as its kind, so it lands in Read whatever it is.
    /// Once a launch, while online, such a card is looked at again; a page
    /// that answers sets its title and kind right, once (finding 13).
    func recheckSiteOnly() async {
        guard !offline else { return }
        let waiting = library.items.filter { v in
            v.deletedAt == nil && v.videoId == nil && v.kind == .page && v.checkedAt == nil
                && !rechecked.contains(v.id) && (v.title == v.url || v.title == Page.host(of: v.url))
        }
        for v in waiting {
            rechecked.insert(v.id)
            let url = v.url
            guard let m = await Store.within(8, { await YouTubeClient.shared.page(url) }), m.title != nil else { continue }
            stamp(v.id) { item in
                guard item.title == v.title else { return }   // he renamed it meanwhile
                self.apply(m, to: &item)
                item.checkedAt = Date()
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
            say(v.kind.isTimed ? "Unwatched — back on Watch" : "Unread — back on Read",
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

    /// `at`: where in an article it was made (0 … 1), for marks made while reading.
    func addMark(to id: String, seconds: Int?, text: String, at: Double? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || seconds != nil else { return }
        let m = Mark(seconds: seconds, text: t, at: at)
        if let at {
            markPlaces[id, default: [:]][m.id] = at
            writeMarkPlaces(id, [m.id: at])
        }
        stamp(id) { $0.marks.append(m) }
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

// MARK: - Demo articles (test runs only; invented words)

extension Store {
    static func seedReading() -> [ReadingCopy] {
        func p(_ t: String) -> ReadBlock { ReadBlock(.paragraph, t) }
        func h(_ t: String) -> ReadBlock { ReadBlock(.heading, t, level: 2) }
        func li(_ t: String, _ n: Int? = nil) -> ReadBlock { ReadBlock(.item, t, number: n) }
        func q(_ t: String) -> ReadBlock { ReadBlock(.quote, t) }
        let sleep = ReadingCopy(id: "seed-article", url: "https://example.com/sleep", blocks: [
            p("Most of us treat sleep as the part of the day when nothing happens. The lights go out, the phone goes face down, and we pick up where we left off eight hours later. But the brain is busy all night, and much of what it does there decides how well the next day goes."),
            p("Researchers who watch sleeping volunteers see the same pattern again and again: a slow slide into deep sleep, a lighter stretch with vivid dreams, then the whole cycle once more, four or five times a night."),
            h("What deep sleep does"),
            p("In the first half of the night the slow, deep waves dominate. This is when the day's events are replayed and moved from short-term storage into a longer-lasting place. People who learn a list of words in the evening remember more of it after a full night than after the same hours awake."),
            q("Sleep is not the absence of work. It is a different kind of work."),
            p("Deep sleep also clears out the by-products of a busy brain. Fluid flows more freely between the cells while we sleep, and it carries away what the day left behind."),
            h("Three habits that help most"),
            li("Go to bed and get up at the same time, weekends included.", 1),
            li("Keep the bedroom cool, dark and quiet.", 2),
            li("Leave the screen in another room for the last half hour.", 3),
            p("None of these is new, and none of them is hard. The trick is doing them on the nights when it would be easier not to — which, it turns out, is most nights."),
            h("When it goes wrong"),
            p("One short night is rarely a problem; the body catches up. A long run of short nights is different. Attention drifts, moods sharpen, and the memory that deep sleep was meant to file away is simply not there the next morning."),
            p("If you take one thing from all this, let it be the first habit. A steady rhythm does more than any gadget, pill or tea, and it costs nothing at all."),
        ])
        let walk = ReadingCopy(id: "seed-walk", url: "https://example.com/walk", blocks: [
            p("A walk before breakfast is the cheapest habit there is. Twenty minutes outside, in daylight, sets the body clock for the whole day and makes the evening easier."),
            p("You do not need a route, a watch or a goal. Just go out of the door and come back when the coffee is calling."),
            h("Why the morning"),
            p("Light early in the day is the strongest signal the body clock gets. Even on a grey day there is far more light outside than in any kitchen."),
            p("People who walk in the morning tend to fall asleep earlier and wake more easily. The walk itself matters less than the light that comes with it."),
        ])
        let bread = ReadingCopy(id: "seed-bread", url: "https://example.com/bread", blocks: [
            p("Yeast is a living thing, and bread rises because it is hungry. Give it flour and water and a little warmth, and it turns the sugars in the flour into gas and flavour."),
            h("Slow is better"),
            p("A dough left in a cool place overnight tastes deeper than one rushed in an hour. The yeast has time to do more than make bubbles."),
            li("Use less yeast than the packet says."),
            li("Let the dough rise in the fridge."),
            li("Bake it hot, straight from the cold."),
            p("The crust will be darker, the crumb more open, and the kitchen will smell like a bakery for the rest of the morning."),
        ], wordCount: 1_300)   // stands for the whole long guide: "6 min", not under 5

        return [sleep, walk, bread]
    }
}
