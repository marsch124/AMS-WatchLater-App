import SwiftUI
#if os(macOS)
import AppKit
#endif

// How it works as pictures (0.10, his rule of 27 Nov 2026: "No human can read this stuff").
// The recipe of AMS Packing 0.131: a picture of the real screen with invented values
// (Guide.xcassets: the day picture, and the night one for the dark look — so it follows
// the device), its numbered circles (guide-marks.json, in the picture's own points), the
// part's short lines, and a tap that opens the part bigger in a sheet.
// Pictures come from `testGuidePictures` + tools/guide-pictures.py.
// Ids: `guide-part-<n>`, `guide-picture-<name>` (a button), `guide-viewer`, `guide-viewer-done`,
// `guide-signs`.

/// One line of a part; with a number when it explains the circle with that number on the picture.
struct GuideLine: Hashable {
    let n: Int?
    let text: String
}

/// A part of How it works: its tab's colour, its title, its picture (nil = lines only) and lines.
struct GuidePart: Identifiable {
    var id: String { title }
    let tab: TabTheme
    let title: String
    var picture: String? = nil
    let lines: [GuideLine]
}

/// Each picture's size and circles, read once from guide-marks.json.
enum GuideCircles {
    struct Picture: Decodable {
        let size: [Double]
        let marks: [[Double]]
        var natural: CGSize { CGSize(width: size.first ?? 0, height: size.count > 1 ? size[1] : 0) }
        /// Circle n's place on the picture, in its own points; nil = that circle is not on it.
        func place(_ n: Int) -> CGPoint? {
            marks.first { $0.count == 3 && Int($0[0]) == n }.map { CGPoint(x: $0[1], y: $0[2]) }
        }
        var numbers: [Int] { marks.compactMap { $0.first.map(Int.init) } }
    }

    static let all: [String: Picture] = {
        guard let url = Bundle.main.url(forResource: "guide-marks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let read = try? JSONDecoder().decode([String: Picture].self, from: data) else { return [:] }
        return read
    }()

    /// The picture and its circles — nil when the app has no such picture (then the part shows lines only).
    static func picture(_ name: String?) -> Picture? {
        guard let name, let p = all[name], p.natural.width > 0, hasImage("guide-\(name)") else { return nil }
        return p
    }

    private static func hasImage(_ asset: String) -> Bool {
        #if os(macOS)
        return NSImage(named: asset) != nil
        #else
        return UIImage(named: asset) != nil
        #endif
    }
}

/// The numbered circle on a picture and before its line: black by day, white by night, with a
/// thin ring, so it shows on any colour of the picture.
struct GuideNumber: View {
    let n: Int
    var size: CGFloat = 20
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Text(String(n))
            .font(.system(size: size * 0.62, weight: .bold, design: .rounded))
            .foregroundStyle(dark ? Color.black : Color.white)
            .frame(width: size, height: size)
            .background(Circle().fill(dark ? Color.white : Color(white: 0.12)))
            .overlay(Circle().stroke(dark ? Color.black.opacity(0.55) : Color.white, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// A picture of the real screen with its circles — as wide as it really is, or narrower when
/// there is less room; never wider unless `fill` (the bigger view).
struct GuidePicture: View {
    let name: String
    let picture: GuideCircles.Picture
    var fill = false
    var circle: CGFloat = 20

    var body: some View {
        let natural = picture.natural
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Image("guide-\(name)").resizable().interpolation(.high)
            .aspectRatio(natural, contentMode: .fit)
            .frame(maxWidth: fill ? .infinity : natural.width)
            .clipShape(shape)
            .overlay(shape.stroke(Paper.line, lineWidth: 1))
            .overlay {
                GeometryReader { g in
                    let scale = g.size.width / max(natural.width, 1)
                    ForEach(picture.numbers, id: \.self) { n in
                        if let p = picture.place(n) {
                            GuideNumber(n: n, size: circle).position(x: p.x * scale, y: p.y * scale)
                        }
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

/// A part's lines: the numbered circle before a line that explains one on the picture, else a
/// dot in the part's colour.
struct GuideLines: View {
    let lines: [GuideLine]
    let tint: Color
    /// The numbers the picture really carries; a line whose circle is not on it gets a dot.
    var numbers: Set<Int> = []
    var big = false

    var body: some View {
        VStack(alignment: .leading, spacing: big ? 8 : 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let n = line.n, numbers.contains(n) {
                        GuideNumber(n: n, size: big ? 20 : 18)
                    } else {
                        Circle().fill(tint).frame(width: 6, height: 6).offset(y: -2)
                            .frame(width: big ? 20 : 18)
                    }
                    Text(line.text).font(big ? .body : .callout).foregroundStyle(Paper.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// One part of How it works: its title in its tab's colour, its picture (a tap opens it bigger —
/// the screen says so under it), and its lines. Container `guide-part-<n>`.
struct GuidePartCard: View {
    let n: Int
    let part: GuidePart
    var open: (Int) -> Void = { _ in }

    var body: some View {
        let picture = GuideCircles.picture(part.picture)
        VStack(alignment: .leading, spacing: 10) {
            Text(part.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(part.tab.ink)
            if let picture, let name = part.picture {
                VStack(alignment: .trailing, spacing: 4) {
                    Button { open(n) } label: {
                        GuidePicture(name: name, picture: picture)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Picture of \(part.title). Shows it bigger")
                    .accessibilityIdentifier("guide-picture-\(name)")
                    // What a tap does, said on the screen itself (his sign rule, 19 Nov 2026).
                    Button { open(n) } label: {
                        Text(GuidePartCard.biggerWords)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(part.tab.ink)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .overlay(Capsule().stroke(part.tab.accent, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            GuideLines(lines: part.lines, tint: part.tab.accent, numbers: Set(picture?.numbers ?? []))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CardFrame())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide-part-\(n)")
    }

    #if os(macOS)
    static let biggerWords = "Click to see it bigger"
    #else
    static let biggerWords = "Tap to see it bigger"
    #endif
}

/// The part bigger, in a sheet of its own: the picture as wide as the sheet (1.5 times on the
/// Mac, as far as the screen allows) with its circles, its lines under it, and Done (Escape on
/// the Mac). On the iPhone, pinch or double-tap zooms the picture further.
struct GuideViewer: View {
    let part: GuidePart
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        let picture = GuideCircles.picture(part.picture)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(part.title).font(.system(size: 20, weight: .bold)).foregroundStyle(part.tab.ink)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button { dismiss() } label: {
                    Text("Done").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Capsule().fill(part.tab.accent))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("guide-viewer-done")
            }
            .padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let picture, let name = part.picture {
                        zoomed(GuidePicture(name: name, picture: picture, fill: true, circle: 24))
                        #if os(iOS)
                        Text("Pinch or double-tap the picture to zoom.")
                            .font(.footnote).foregroundStyle(Paper.inkSoft)
                        #endif
                    }
                    GuideLines(lines: part.lines, tint: part.tab.accent,
                               numbers: Set(picture?.numbers ?? []), big: true)
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .scrollDisabled(zoom > 1)
        }
        .background(Paper.bg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide-viewer")
        #if os(macOS)
        .frame(width: GuideViewer.macWidth(picture?.natural))
        .frame(minHeight: 420, idealHeight: 700)
        #endif
    }

    @ViewBuilder private func zoomed(_ view: GuidePicture) -> some View {
        #if os(iOS)
        view
            .scaleEffect(min(4, max(1, zoom * pinch)))
            .zIndex(1)
            .gesture(MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in zoom = min(4, max(1, zoom * value.magnification)) })
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.25)) { zoom = zoom > 1 ? 1 : 2 }
            }
        #else
        view
        #endif
    }

    #if os(macOS)
    /// 1.5 times the picture, as far as the screen allows, never under 480 points.
    static func macWidth(_ natural: CGSize?) -> CGFloat {
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let want = (natural?.width ?? 400) * 1.5 + 32
        return max(480, min(want, screen.width - 120))
    }
    #endif
}

// MARK: - Signs in this app

/// One sign: the real mark as the app draws it, and its meaning in a few plain words.
struct GuideSign: Identifiable {
    let id: String
    let meaning: String
    let mark: AnyView
}

/// "Signs in this app" (0.10): every mark and colour that means something — one meaning each.
struct GuideSignsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Signs in this app").font(.system(size: 17, weight: .semibold)).foregroundStyle(TabTheme.settings.ink)
            ForEach(Guide.signs) { s in
                HStack(alignment: .center, spacing: 12) {
                    s.mark.frame(minWidth: 92, alignment: .leading)
                    Text(s.meaning).font(.callout).foregroundStyle(Paper.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("guide-sign-\(s.id)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CardFrame())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide-signs")
    }
}

/// A small capsule the way the card draws its corner buttons, for the signs list.
struct SignCapsule<M: View>: View {
    let word: String
    var on = false
    var tint: Color = TabTheme.watch.accent
    @ViewBuilder let mark: M
    var body: some View {
        HStack(spacing: 4) { mark; Text(word).font(.system(size: 15, weight: .semibold)) }
            .foregroundStyle(on ? Paper.onAccent : Paper.ink)
            .padding(.leading, 7).padding(.trailing, 10).frame(height: 30)
            .background(Capsule().fill(on ? AnyShapeStyle(tint) : AnyShapeStyle(Paper.shade)))
    }
}

/// A small badge the way the card's picture shows length facts.
struct SignBadge: View {
    let text: String
    let fill: Color
    var body: some View {
        Text(text).font(Type.badge).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(fill))
    }
}
