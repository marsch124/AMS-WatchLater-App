import SwiftUI
import WatchLaterCore

// MARK: - Read (indigo, 0.11)

/// Articles and pages waiting to be read — Watch keeps what plays. Each row:
/// the picture, the title, the site and the reading time (once the clean copy
/// is there), and a thin line of how far he has read once he has started.
struct ReadTab: View {
    @EnvironmentObject private var store: Store
    @State private var opened: OpenItem?
    @State private var adding = false
    /// 0.12: "Under 5 min" — only the short reads.
    @State private var shortOnly = false

    var body: some View {
        let lib = store.library.reading
        let all = Shelf().apply(to: lib)
        let rows = shortOnly ? ReadTime.short(all, words: store.readWords) : all
        ZStack(alignment: .bottom) {
            TabScreen {
                ScreenTitle(title: "Read", identifier: "wl-screen-read") {
                    // The same minutes as the rows: only copies that are there count.
                    let mins = rows.compactMap { store.readWords[$0.id].map { ReadTime.minutes(words: $0) } }.reduce(0, +)
                    Text(mins > 0 ? "\(rows.count) · \(mins) min" : "\(rows.count)")
                        .font(Type.small).foregroundStyle(Paper.accentInk)
                        .accessibilityIdentifier("wl-read-tally")
                }
                if !all.isEmpty {
                    HStack(spacing: 8) {
                        Pill(title: "All", on: !shortOnly, identifier: "wl-read-all") { shortOnly = false }
                        Pill(title: "Under 5 min", on: shortOnly, identifier: "wl-read-short") { shortOnly = true }
                        Spacer(minLength: 0)
                    }
                }
                if all.isEmpty {
                    EmptyNote(art: GlyphArt.read, title: "Nothing to read.",
                              text: "Share an article to WatchLater, or paste its link with Add. It waits here, with a clean copy to read.",
                              identifier: "wl-read-empty")
                } else if rows.isEmpty {
                    // Why the short list is empty, in one sentence.
                    let waiting = all.contains { store.copyPending($0.id) }
                    EmptyNote(art: GlyphArt.read,
                              title: waiting ? "No short reads yet — copies are still being made" : "No reads under 5 minutes",
                              text: "All shows every article.",
                              identifier: "wl-read-short-empty")
                } else {
                    ForEach(rows) { v in
                        ReadRow(item: v, words: store.readWords[v.id], progress: store.readAt[v.id]) { opened = OpenItem(id: v.id) }
                            .contextMenu {
                                Button("Done reading") { store.setWatched(v, true) }
                                Button("Remove", role: .destructive) { store.bin(v) }
                            }
                    }
                }
                Color.clear.frame(height: 60)
            }
            addButton.padding(.bottom, 10)
        }
        .itemSheet($opened)
        .sheet(isPresented: $adding) {
            AddSheet().environment(\.theme, .read).tint(TabTheme.read.accent)
        }
        .onAppear {
            // Places kept on the other device show in the progress lines.
            store.refreshReadingPositions()
            store.refreshReadWords()
            if let id = store.takeLaunchOpen() { opened = OpenItem(id: id) }
        }
    }

    private var addButton: some View {
        Button { adding = true } label: {
            HStack(spacing: 10) {
                PlusMark(size: 20, weight: 3)
                Text(store.busy ?? "Add").font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(Paper.onAccent)
            .padding(.horizontal, 22).padding(.vertical, 13)
            .background(Capsule().fill(Paper.accent))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("wl-read-add")
    }
}

/// One article waiting: as tall as its words.
struct ReadRow: View {
    let item: Video
    /// The clean copy's words (0.12); nil while there is no copy — then no time is shown.
    let words: Int?
    /// How far he has read (0 … 1); nil before he has started.
    let progress: Double?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    ThumbImage(item: item)
                        .frame(width: 96, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title.isEmpty ? item.url : item.title)
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(Paper.ink)
                            .multilineTextAlignment(.leading).lineLimit(2)
                        Text(meta).font(Type.small).foregroundStyle(Paper.inkSoft).lineLimit(1)
                        KnowledgeLine(item: item)
                    }
                    Spacer(minLength: 0)
                }
                if let p = progress, p > 0.01 {
                    HStack(spacing: 8) {
                        ProgressLine(value: p)
                        Text(p >= 0.995 ? "Read to the end" : "\(Int((p * 100).rounded())) % read")
                            .font(.footnote).foregroundStyle(Paper.accentInk)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("wl-read-progress-\(item.id)")
                }
            }
            .padding(10)
            .modifier(CardFrame())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("wl-open-\(item.id)")
    }

    private var meta: String {
        var parts: [String] = []
        if !item.channel.isEmpty { parts.append(item.channel) }
        else if let h = Page.host(of: item.url) { parts.append(h) }
        // The reading time of the clean copy itself — nothing until it is there.
        if let t = ReadTime.label(words: words) { parts.append(t) }
        return parts.joined(separator: " · ")
    }
}
