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
    case loading
    case ready(ReadingCopy)
    case trouble(String)

    var copy: ReadingCopy? { if case .ready(let c) = self { return c }; return nil }
}

/// How far down the text he is. Changes with every scroll, so it is kept out
/// of the page's own state — only the small views that show it redraw.
final class ReadTracker: ObservableObject {
    @Published private(set) var percent = 0
    /// 0 … 1: the share of the text above the top of the screen.
    private(set) var at: Double = 0
    /// Moved since the page opened (by him, or by coming back to his place).
    private(set) var moved = false
    private var firstTop: CGFloat?

    func update(text r: CGRect, viewport: CGFloat) {
        guard r.height > 1, viewport > 1 else { return }
        if firstTop == nil { firstTop = r.minY }
        var a = Double(-r.minY / r.height)
        // The end of the text is on screen and he has scrolled: read to the end.
        if r.maxY <= viewport + 8, r.minY < (firstTop ?? 0) - 20 { a = 1 }
        a = min(max(a, 0), 1)
        if abs(a - at) > 0.0005 { moved = moved || r.minY < (firstTop ?? 0) - 4; at = a }
        let p = Int((a * 100).rounded())
        if p != percent { percent = p }
    }

    func start(at a: Double) { at = a; percent = Int((a * 100).rounded()); moved = true }
}

struct TextFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let n = nextValue()
        if n != .zero { value = n }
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
                .onPreferenceChange(TextFrameKey.self) { tracker.update(text: $0, viewport: outer.size.height) }
                .modifier(ReaderPlace(copy: reading.copy, start: store.readAt[itemID], jumpTo: $jumpTo,
                                      tracker: tracker, proxy: proxy))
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
                        .onPreferenceChange(TextFrameKey.self) { tracker.update(text: $0, viewport: outer.size.height) }
                        .modifier(ReaderPlace(copy: reading.copy, start: store.readAt[itemID], jumpTo: $jumpTo,
                                              tracker: tracker, proxy: proxy))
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
            if reading.copy != nil, let u = v.watchURL {
                Button { openURL(u) } label: {
                    Text("Open the page").font(.subheadline.weight(.semibold)).foregroundStyle(Paper.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wl-reader-original")
            }
        }
    }

    private func readerMeta(_ v: Video) -> String {
        var parts: [String] = []
        if !v.channel.isEmpty { parts.append(v.channel) }
        // The card's own reading time first, so the row and the page never disagree.
        if let s = v.seconds { parts.append("\(max(1, s / 60)) min read") }
        else if let c = reading.copy { parts.append("\(c.minutes) min read") }
        parts.append(Clock.age(of: v, now: Date()))
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    func readerText(_ v: Video) -> some View {
        switch reading {
        case .loading:
            HStack(spacing: 10) {
                ProgressView()
                Text("Making a clean copy of the page…").font(.body).foregroundStyle(Paper.inkSoft)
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
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(copy.blocks.enumerated()), id: \.offset) { i, b in
                    ReadBlockView(block: b).id("rb-\(i)")
                }
            }
            .textSelection(.enabled)
            .background(GeometryReader { g in
                Color.clear.preference(key: TextFrameKey.self, value: g.frame(in: .named("reader")))
            })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("wl-reader-text")
        }
    }

    /// At the bottom of the phone's page: keep a thought where you are, or finish.
    func readerBar(_ v: Video) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if reading.copy != nil { ReadProgress(tracker: tracker) }
            if keeping {
                HStack(spacing: 8) {
                    TextField("A quote, or what you think", text: $markText)
                        .textFieldStyle(.plain).font(.body).foregroundStyle(Paper.ink)
                        .submitLabel(.done)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Paper.bg)
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Paper.line)))
                        .focused($focus, equals: .text)
                        .onSubmit { keepHere(v) }
                        .accessibilityIdentifier("wl-reader-keep-text")
                    GoButton(title: "Keep", identifier: "wl-reader-keep-save") { keepHere(v) }
                }
                HStack {
                    if reading.copy != nil {
                        Text("Kept at \(Int((keepAt * 100).rounded())) % of the text").font(.footnote).foregroundStyle(Paper.inkSoft)
                    }
                    Spacer()
                    Button("Cancel") { keeping = false; markText = ""; markMissing = nil; focus = nil }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Paper.accent).buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("wl-reader-keep-cancel")
                }
                if let markMissing {
                    Text(markMissing).font(.footnote).foregroundStyle(Paper.amber)
                }
            } else {
                HStack(spacing: 10) {
                    QuietButton(identifier: "wl-reader-keep") {
                        keepAt = tracker.at; keeping = true; focus = .text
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

    private func keepHere(_ v: Video) {
        let t = markText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { markMissing = "Write the quote or the thought first."; return }
        // Without the clean text there is no place to keep — a plain thought.
        let place: Double? = reading.copy != nil ? keepAt : nil
        store.addMark(to: v.id, seconds: nil, text: t, at: place)
        store.say(place.map { "Kept at \(Int(($0 * 100).rounded())) %" } ?? "Kept")
        markText = ""; markMissing = nil; keeping = false; focus = nil
    }

    // MARK: Loading and the place he left off

    func loadReadingIfNeeded() async {
        guard let v = item, v.kind.isReading else { return }
        if reading.copy != nil { return }
        reading = .loading
        reading = await store.loadReading(v)
    }

    /// Kept when the page closes, the app goes to the background, or he is done.
    func keepReadingPosition() {
        guard let v = item, v.kind.isReading, reading.copy != nil, tracker.moved else { return }
        store.setReadingPosition(v.id, tracker.at)
    }
}

/// Comes back to where he left off once the text is there, and goes to a
/// mark's place when its "at 40 %" is tapped.
private struct ReaderPlace: ViewModifier {
    let copy: ReadingCopy?
    let start: Double?
    @Binding var jumpTo: Double?
    let tracker: ReadTracker
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content
            .task(id: copy?.id) {
                guard let copy, let s = start, s > 0.01 else { return }
                try? await Task.sleep(nanoseconds: 250_000_000)
                proxy.scrollTo("rb-\(copy.block(at: s))", anchor: .top)
                tracker.start(at: s)
            }
            .onChange(of: jumpTo) { _, j in
                guard let j, let copy else { return }
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("rb-\(copy.block(at: j))", anchor: .top) }
                jumpTo = nil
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
