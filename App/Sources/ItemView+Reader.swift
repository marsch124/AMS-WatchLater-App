import SwiftUI
import WatchLaterCore

// MARK: - Read later (0.11): the reading page
//
// An article or a page opens as clean text — Safari Reader, Instapaper and
// Matter were the models: the words in Apple's own text styles, a comfortable
// line length, the place he left off remembered. The marks and the Notes box
// are the video page's, so everything he keeps lives in one place.

/// The clean copy, while it is being made, or why there is none.
enum ReadingLoad: Equatable {
    /// What it is doing now, said beside the spinner.
    case loading(String)
    case ready(ReadingCopy)
    case trouble(String)

    static let making = "Making a clean copy of the page…"
    static let fromCloud = "The copy is coming from iCloud…"
    static let placeFromCloud = "Getting your place from iCloud…"

    var copy: ReadingCopy? { if case .ready(let c) = self { return c }; return nil }
}

/// How far down the text he is. Changes with every scroll, so it is kept out
/// of the page's own state — only the small views that show it redraw.
///
/// One measure everywhere (0.11 review, finding 1): the block at the top of the
/// screen and how far down it the top is, as a share of the letters
/// (`ReadingCopy.place`). The saved place, the way back to it, a mark's place
/// and a jump to a mark all use it. After the page puts him back somewhere, the
/// place stays exactly as it was until he scrolls away — so opening and closing
/// never moves it.
final class ReadTracker: ObservableObject {
    @Published private(set) var percent = 0
    /// 0 … 1: the place in the text.
    private(set) var at: Double = 0
    /// There is a place worth keeping: he scrolled, or the page put him back.
    private(set) var moved = false
    /// When he was last at this place (a place put back keeps its own date).
    private(set) var movedAt = Date.distantPast
    private var copy: ReadingCopy?
    /// The copy's letters, counted once per copy, not on every scroll frame.
    private var measure: TextMeasure?
    /// Where the text sat once laid out or put back; until he scrolls away from it the place stays.
    private var settled: (block: Int, y: CGFloat)?
    /// Until then the text is still settling (the sheet sliding up, the jump
    /// landing, lazy rows measuring themselves): the baseline follows it, and
    /// nothing counts as his scrolling.
    private var calmUntil: Date?
    private var live = false
    /// The copy this layout's scroll view has been placed for (a new layout or a new copy places again).
    private(set) var placedFor: Date?

    func use(_ c: ReadingCopy) { copy = c; measure = TextMeasure(c); placedFor = c.fetchedAt }

    /// A new scroll view (the Mac window crossed the wide size, the iPad turned):
    /// it will be placed again, from the live place.
    func relayout() { placedFor = nil; settled = nil; calmUntil = nil; live = false }

    static let settling: TimeInterval = 0.8

    /// The page brought him to `a` (his saved place, a mark, a new layout).
    /// `when`: the date of that place — now, when he chose it.
    func putBack(at a: Double, block: Int, when: Date) {
        set(a); moved = true; movedAt = when
        settled = nil; live = false; calmUntil = Date().addingTimeInterval(ReadTracker.settling)
    }

    /// A fresh page with no place yet: wait for him to scroll.
    func fresh() { settled = nil; live = false; calmUntil = Date().addingTimeInterval(ReadTracker.settling) }

    /// `frames`: block index → frame in the scroll view (0 = the top of what is on screen).
    func update(frames: [Int: CGRect], viewport: CGFloat) {
        guard let copy, let measure, viewport > 1, !frames.isEmpty else { return }
        let keys = frames.keys.sorted()
        guard let top = keys.first(where: { frames[$0]!.maxY > 0.5 }) ?? keys.last, let r = frames[top] else { return }
        if let c = calmUntil {
            if Date() < c { settled = (top, r.minY); return }
            calmUntil = nil
        }
        guard let base = settled else { settled = (top, r.minY); return }
        if !live {
            guard base.block != top || abs(base.y - r.minY) > 12 else { return }
            live = true
        }
        var a = measure.place(block: top, fraction: r.height > 1 ? Double(-r.minY / r.height) : 0)
        // The end of the text is on screen: read to the end.
        if let last = frames[copy.blocks.count - 1], last.maxY <= viewport + 8 { a = 1 }
        moved = true
        movedAt = Date()
        set(a)
    }

    private func set(_ a: Double) {
        at = min(max(a, 0), 1)
        let p = Int((at * 100).rounded())
        if p != percent { percent = p }
    }
}

/// Each block's frame in the reading scroll view, for the blocks laid out now.
struct BlockFramesKey: PreferenceKey {
    static var defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// "Kept at 40 % — where you are reading", live under the Keep button.
struct KeepsPlace: View {
    @ObservedObject var tracker: ReadTracker
    var body: some View {
        Text("Kept at \(tracker.percent) % — where you are reading")
            .font(Type.small).foregroundStyle(Paper.inkSoft)
    }
}

/// The thin line of how far he has read, with the number beside it.
struct ReadProgress: View {
    @ObservedObject var tracker: ReadTracker
    var body: some View {
        HStack(spacing: 8) {
            ProgressLine(value: Double(tracker.percent) / 100)
            Text("\(tracker.percent) %").font(.footnote.monospacedDigit()).foregroundStyle(Paper.inkSoft)
                .frame(minWidth: 38, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Read \(tracker.percent) percent")
        .accessibilityIdentifier("wl-reader-progress")
    }
}

/// A thin line: the track in the tab's soft colour, the part done in full colour.
struct ProgressLine: View {
    let value: Double
    var height: CGFloat = 3
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Paper.accentSoft)
                Capsule().fill(Paper.accent).frame(width: max(height, g.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

extension ItemView {

    /// The widest the text gets — about 75 letters a line, easy on the eyes.
    static let readingWidth: CGFloat = 680

    // MARK: Layouts

    /// The phone, and a narrow window: one column, the text first, and a bar
    /// at the bottom to keep a thought or finish.
    func readerNarrow(_ v: Video) -> some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        topBar(v)
                        readerHeading(v)
                        readerText(v)
                        if !v.isOpen { doneRow(v) }
                        marks(v)
                        notes(v)
                        connected(v)
                        tagRow(v)
                    }
                    .frame(maxWidth: ItemView.readingWidth, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 30)
                    .frame(maxWidth: .infinity)
                }
                .coordinateSpace(name: "reader")
                .scrollDismissesKeyboard(.interactively)
                .modifier(ReaderPlace(copy: reading.copy, start: readingStart, jumpTo: $jumpTo, spot: $readSpot,
                                      tracker: tracker, proxy: proxy, viewport: outer.size.height))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { readerBar(v) }
        .overlay(alignment: .topLeading) { LayoutMarker(id: "wl-layout-reader") }
    }

    /// The Mac's big window: the text centred on the left, his marks and notes
    /// in a column on the right.
    func readerWide(_ v: Video) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            topBar(v).padding(.horizontal, 20).padding(.top, 20)
            if reading.copy != nil { ReadProgress(tracker: tracker).padding(.horizontal, 20) }
            HStack(alignment: .top, spacing: 0) {
                GeometryReader { outer in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                readerHeading(v)
                                readerText(v)
                            }
                            .frame(maxWidth: ItemView.readingWidth, alignment: .leading)
                            .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 60)
                            .frame(maxWidth: .infinity)
                        }
                        .coordinateSpace(name: "reader")
                        .modifier(ReaderPlace(copy: reading.copy, start: readingStart, jumpTo: $jumpTo, spot: $readSpot,
                                              tracker: tracker, proxy: proxy, viewport: outer.size.height))
                    }
                }
                Rectangle().fill(Paper.line).frame(width: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        doneRow(v)
                        composer(v)
                        marks(v)
                        notes(v)
                        connected(v)
                        tagRow(v)
                    }
                    .padding(20)
                    .padding(.bottom, 30)
                }
                .frame(width: 380)
            }
        }
        .overlay(alignment: .topLeading) { LayoutMarker(id: "wl-layout-reader-wide") }
    }

    // MARK: Parts

    func readerHeading(_ v: Video) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(v.title.isEmpty ? v.url : v.title)
                .font(.title.weight(.bold)).foregroundStyle(Paper.accentInk)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("wl-item-title")
            Text(readerMeta(v)).font(.subheadline).foregroundStyle(Paper.inkSoft)
            if reading.copy != nil {
                HStack(spacing: 18) {
                    if let u = v.watchURL {
                        Button { openURL(u) } label: {
                            Text("Open the page").font(.subheadline.weight(.semibold)).foregroundStyle(Paper.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("wl-reader-original")
                    }
                    // A bad first copy (a paywall teaser, a consent page) is not kept forever.
                    if !store.offline {
                        Button { Task { await makeNewCopy(v) } } label: {
                            Text("Make a new copy").font(.subheadline.weight(.semibold)).foregroundStyle(Paper.accent)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("wl-reader-recopy")
                    }
                }
            }
        }
    }

    private func readerMeta(_ v: Video) -> String {
        var parts: [String] = []
        if !v.channel.isEmpty { parts.append(v.channel) }
        // 0.12: the one reading time, the same as the row's.
        if let m = ReadTime.articleMinutes(v, words: store.readWords) { parts.append("\(m) min") }
        parts.append(Clock.age(of: v, now: Date()))
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    func readerText(_ v: Video) -> some View {
        switch reading {
        case .loading(let doing):
            HStack(spacing: 10) {
                ProgressView()
                Text(doing).font(.body).foregroundStyle(Paper.inkSoft)
            }
            .padding(.vertical, 20)
            .accessibilityIdentifier("wl-reader-loading")
        case .trouble(let why):
            VStack(alignment: .leading, spacing: 12) {
                Text(why).font(.body).foregroundStyle(Paper.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("wl-reader-trouble")
                if !v.blurb.isEmpty {
                    Text(v.blurb).font(.body).foregroundStyle(Paper.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let u = v.watchURL {
                    GoButton(title: "Open the page", identifier: "wl-reader-open") { openURL(u) }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(CardFrame())
        case .ready(let copy):
            // Drawn lazily, so a huge page does not lay out all at once (finding 9);
            // each block says where it is, for the place in the text.
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(ReadRowItem.rows(copy)) { row in
                    ReadBlockView(block: row.block)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        #if os(macOS)
                        // The Mac: no text selection on the text, so a right-click
                        // opens this menu and not the system's own (Copy is here).
                        .contextMenu {
                            if row.block.kind != .heading {
                                Button("Keep as a thought") { quoteAsThought(copy, block: row.index) }
                                    .accessibilityIdentifier("wl-reader-quote")
                            }
                            Button("Copy paragraph") { Clipboard.set(row.block.text) }
                                .accessibilityIdentifier("wl-reader-copy")
                        }
                        #else
                        // 0.12: hold a paragraph to keep it as a thought.
                        .contextMenu {
                            if row.block.kind != .heading {
                                Button("Keep as a thought") { quoteAsThought(copy, block: row.index) }
                                    .accessibilityIdentifier("wl-reader-quote")
                            }
                        }
                        #endif
                        .background(GeometryReader { g in
                            Color.clear.preference(key: BlockFramesKey.self, value: [row.index: g.frame(in: .named("reader"))])
                        })
                        .overlay(alignment: .topLeading) {
                            // The exact spot inside the block to come back to (round 2, finding 8).
                            if let spot = readSpot, spot.block == row.index, spot.fraction > 0.001 {
                                GeometryReader { g in
                                    VStack(spacing: 0) {
                                        Color.clear.frame(width: 1, height: g.size.height * spot.fraction)
                                        Color.clear.frame(width: 1, height: 1).id(ReadRowItem.spotID)
                                    }
                                }
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                            }
                        }
                }
            }
            #if os(iOS)
            .textSelection(.enabled)
            #endif
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("wl-reader-text")
        }
    }

    /// At the bottom of the phone's page: keep a thought where you are, or finish.
    func readerBar(_ v: Video) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if reading.copy != nil { ReadProgress(tracker: tracker) }
            if keeping {
                HStack(alignment: .bottom, spacing: 8) {
                    thoughtBox(fill: Paper.bg, lines: quoteAt != nil ? 8 : 3, identifier: "wl-reader-keep-text") {
                        keeping = false; markText = ""; markMissing = nil; quoteAt = nil; focus = nil
                    }
                    GoButton(title: "Keep", keys: focus == .text ? ItemView.keepKeys : nil, shortcut: focus == .text ? ItemView.keepShortcut : nil,
                             identifier: "wl-reader-keep-save") { keepHere(v) }
                }
                HStack {
                    if reading.copy != nil {
                        Text("Kept at \(Int((keepAt * 100).rounded())) % of the text").font(.footnote).foregroundStyle(Paper.inkSoft)
                    }
                    Spacer()
                    Button("Cancel") { keeping = false; markText = ""; markMissing = nil; quoteAt = nil; focus = nil }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Paper.accent).buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("wl-reader-keep-cancel")
                }
                if let markMissing {
                    Text(markMissing).font(.footnote).foregroundStyle(Paper.amber)
                }
            } else {
                if reading.copy != nil {
                    // The hold is not visible: the screen says it (0.12).
                    #if os(macOS)
                    Text("Or right-click a paragraph to quote it").font(.footnote).foregroundStyle(Paper.inkSoft)
                        .accessibilityIdentifier("wl-reader-quote-hint")
                    #else
                    Text("Or hold a paragraph to quote it").font(.footnote).foregroundStyle(Paper.inkSoft)
                        .accessibilityIdentifier("wl-reader-quote-hint")
                    #endif
                }
                HStack(spacing: 10) {
                    QuietButton(identifier: "wl-reader-keep") {
                        keepAt = tracker.at; quoteAt = nil; keeping = true; focus = .text
                    } label: {
                        HStack(spacing: 6) { PencilMark(size: 16).foregroundStyle(Paper.accent); Text("Keep a thought") }
                    }
                    Spacer(minLength: 0)
                    if v.isOpen {
                        GoButton(title: "Done reading", identifier: "wl-reader-done") {
                            keepReadingPosition()
                            store.setBody(itemID, body_)
                            store.setWatched(v, true)
                            dismiss()
                        }
                    } else {
                        Text("In the Library").font(.subheadline).foregroundStyle(Paper.inkSoft)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
        .background(Paper.card.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Paper.line).frame(height: 1) }
    }

    // MARK: The thought box (0.12)

    /// ⌘↩ keeps a thought on the Mac, shown inside the Keep button; Return
    /// is a new line (his rule: Enter never saves in a note box).
    #if os(macOS)
    static let keepKeys: String? = "⌘↩"
    static let keepShortcut: KeyboardShortcut? = KeyboardShortcut(.return, modifiers: .command)
    #else
    static let keepKeys: String? = nil
    static let keepShortcut: KeyboardShortcut? = nil
    #endif

    /// An article's thought box: it grows with its words (`lines` at most).
    /// iPhone: a vertical field whose Return key says return and starts a new
    /// line. Mac: a text editor, so Return is a new line there too.
    @ViewBuilder
    func thoughtBox(fill: Color, lines: Int, identifier: String, cancel: @escaping () -> Void) -> some View {
        #if os(macOS)
        // A Mac text editor does not say how tall its words are: a fixed
        // height — 3 lines for a thought, 8 with a quote in it.
        TextEditor(text: $markText)
            .font(.body).foregroundStyle(Paper.ink)
            .scrollContentBackground(.hidden)
            .frame(height: CGFloat(quoteAt != nil ? 8 : 3) * 18 + 10)
            .onExitCommand(perform: cancel)
            .overlay(alignment: .topLeading) {
                if markText.isEmpty {
                    Text("A quote, or what you think").font(.body).foregroundStyle(Paper.inkSoft)
                        .padding(.leading, 5).allowsHitTesting(false)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Paper.line)))
            .focused($focus, equals: .text)
            .accessibilityIdentifier(identifier)
        #else
        TextField("A quote, or what you think", text: $markText, axis: .vertical)
            // One axis always, so the box keeps its focus as it grows.
            .lineLimit(1...lines)
            .textFieldStyle(.plain).font(.body).foregroundStyle(Paper.ink)
            .submitLabel(.return)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Paper.line)))
            .focused($focus, equals: .text)
            .accessibilityIdentifier(identifier)
        #endif
    }

    private func keepHere(_ v: Video) {
        let t = markText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { markMissing = "Write the quote or the thought first."; return }
        // Without the clean text there is no place to keep — a plain thought.
        let place: Double? = reading.copy != nil ? keepAt : nil
        store.addMark(to: v.id, seconds: nil, text: t, at: place)
        store.say(place.map { "Kept at \(Int(($0 * 100).rounded())) %" } ?? "Kept")
        markText = ""; markMissing = nil; keeping = false; quoteAt = nil; focus = nil
    }

    /// 0.12 "Keep as a thought": the paragraph, in curly quotes, in the thought
    /// box — kept where the paragraph starts once he taps Keep. Cancel keeps
    /// nothing, as with "Keep a thought". The quote is the mark's own text, so
    /// 0.10 and 0.11 devices show it too.
    func quoteAsThought(_ copy: ReadingCopy, block i: Int) {
        guard copy.blocks.indices.contains(i) else { return }
        let at = copy.measure.starts[i]
        let quote = Quote.thought(from: copy.blocks[i].text)
        // A thought already being written is never thrown away: the quote goes under it.
        let draft = markText.trimmingCharacters(in: .whitespacesAndNewlines)
        markText = draft.isEmpty ? quote : draft + "\n" + quote
        markMissing = nil
        quoteAt = at
        keepAt = at
        keeping = true
        focus = .text
    }

    // MARK: Loading and the place he left off

    func loadReadingIfNeeded() async {
        guard let v = item, v.kind.isReading else { return }
        if reading.copy != nil { return }
        let began = Date()
        reading = .loading(ReadingLoad.making)
        // The other device's newest place first, so the text opens there (finding 2).
        await store.refreshReadingPosition(v.id) { reading = .loading($0) }
        readingStart = store.readAt[v.id]
        reading = await store.loadReading(v, began: began) { reading = .loading($0) }
    }

    /// "Make a new copy": the page is read again and replaces the copy. He
    /// stays at his place — the same share of the text (finding 7). When the
    /// page cannot be read, the old copy stays and the toast says why.
    func makeNewCopy(_ v: Video) async {
        guard let old = reading.copy else { return }
        keepReadingPosition()
        // The old copy waits aside: a new copy can turn out to be a consent wall.
        store.keepSpareCopy(old)
        reading = .loading("Making a new copy of the page…")
        let made = await store.loadReading(v, fresh: true)
        if case .trouble(let why) = made {
            store.dropSpareCopy(old.id)
            reading = .ready(old)
            store.say("The old copy stays. " + why)
        } else {
            reading = made
            store.say("New copy made", undo: { [store] in
                Task { @MainActor in
                    // The old copy shows again only once it is back on disk — never silently not.
                    if await store.restoreCopy(old) { reading = .ready(old) }
                    else { store.say("Undo did not work — the new copy stays") }
                }
            })
        }
    }

    /// Kept when the page closes, the app goes to the background, or he is done.
    func keepReadingPosition() {
        guard let v = item, v.kind.isReading, reading.copy != nil, tracker.moved else { return }
        store.setReadingPosition(v.id, tracker.at, savedAt: tracker.movedAt)
    }
}

/// One block of the copy with its place in it — the row's identity is what
/// a jump scrolls to.
struct ReadRowItem: Identifiable {
    let index: Int
    let block: ReadBlock
    var id: String { ReadRowItem.id(index) }
    static func id(_ i: Int) -> String { "rb-\(i)" }
    /// The invisible dot at the exact spot inside a block (see `ReadSpot`).
    static let spotID = "rb-spot"
    static func rows(_ c: ReadingCopy) -> [ReadRowItem] { c.blocks.enumerated().map { ReadRowItem(index: $0.offset, block: $0.element) } }
}

/// A place as "this block, this far down it" — where the invisible dot goes.
struct ReadSpot: Equatable {
    let block: Int
    let fraction: Double
}

/// Comes back to where he left off once the text is laid out (not after a
/// guessed pause), goes to a mark's place when its "at 40 %" is tapped, and
/// after a new layout or a new copy goes back to where he was just now.
private struct ReaderPlace: ViewModifier {
    let copy: ReadingCopy?
    /// His saved place when the page opened.
    let start: Double?
    @Binding var jumpTo: Double?
    @Binding var spot: ReadSpot?
    let tracker: ReadTracker
    let proxy: ScrollViewProxy
    let viewport: CGFloat

    func body(content: Content) -> some View {
        content
            .onAppear { tracker.relayout() }
            .onPreferenceChange(BlockFramesKey.self) { frames in
                guard let copy, !frames.isEmpty else { return }
                if tracker.placedFor != copy.fetchedAt {
                    place(copy)
                } else {
                    tracker.update(frames: frames, viewport: viewport)
                }
            }
            .onChange(of: jumpTo) { _, j in
                guard let j, let copy else { return }
                let m = copy.measure
                let i = m.block(at: j), f = m.fraction(at: j)
                tracker.putBack(at: j, block: i, when: Date())
                go(to: i, fraction: f, animated: true)
                jumpTo = nil
            }
    }

    /// The text is laid out: put him where he was — the live place once he has
    /// one (a new layout, a new copy), else the place saved when the page opened.
    private func place(_ copy: ReadingCopy) {
        let s = tracker.moved ? tracker.at : (start ?? 0)
        let when = tracker.moved ? tracker.movedAt : .distantPast
        tracker.use(copy)
        guard s > 0.01 else { tracker.fresh(); return }
        let m = copy.measure
        let i = m.block(at: s), f = m.fraction(at: s)
        tracker.putBack(at: s, block: i, when: when)
        go(to: i, fraction: f, animated: false)
    }

    /// To the top of block `i`, then down by `fraction` of its height — so the
    /// place does not creep back to the block's top each time (round 2, finding 8).
    private func go(to i: Int, fraction f: Double, animated: Bool) {
        spot = ReadSpot(block: i, fraction: f)
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(ReadRowItem.id(i), anchor: .top) }
            } else {
                proxy.scrollTo(ReadRowItem.id(i), anchor: .top)
            }
            guard f > 0.001 else { return }
            // The block is laid out now; its dot is there to go to.
            DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0.05)) {
                proxy.scrollTo(ReadRowItem.spotID, anchor: .top)
            }
        }
    }
}

/// One block of the clean text, in Apple's own text styles.
struct ReadBlockView: View {
    let block: ReadBlock
    var body: some View {
        switch block.kind {
        case .heading:
            Text(block.text)
                .font((block.level ?? 2) <= 2 ? .title2.weight(.bold) : .title3.weight(.semibold))
                .foregroundStyle(Paper.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
        case .paragraph:
            Text(block.text).font(.body).lineSpacing(5).foregroundStyle(Paper.ink)
                .fixedSize(horizontal: false, vertical: true)
        case .item:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(block.number.map { "\($0)." } ?? "•").font(.body.weight(.semibold)).foregroundStyle(Paper.accent)
                    .frame(minWidth: 18, alignment: .trailing)
                Text(block.text).font(.body).lineSpacing(5).foregroundStyle(Paper.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .quote:
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 1.5).fill(Paper.accent).frame(width: 3)
                Text(block.text).font(.body.italic()).lineSpacing(5).foregroundStyle(Paper.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)
        }
    }
}
