import Foundation

// MARK: - Read later: a clean copy of an article
//
// Since 0.11. Safari Reader, Instapaper and Matter all do the same two things:
// find the part of the page that is the article, and keep only its words —
// headings, paragraphs, lists and quotes. Menus, ads, share buttons and
// comments stay behind. Everything here is pure functions over the HTML, so it
// is tested without the network.

/// One piece of an article: a heading, a paragraph, a list item or a quote.
public struct ReadBlock: Codable, Equatable, Hashable {
    public enum Kind: String, Codable { case heading, paragraph, item, quote }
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
public struct ReadingCopy: Codable, Equatable {
    public var id: String
    public var url: String
    public var blocks: [ReadBlock]
    public var fetchedAt: Date

    public init(id: String, url: String, blocks: [ReadBlock], fetchedAt: Date = Date()) {
        self.id = id; self.url = url; self.blocks = blocks; self.fetchedAt = fetchedAt
    }

    public var words: Int { blocks.reduce(0) { $0 + Readability.words($1.text) } }

    /// Minutes at 230 words a minute, never under one.
    public var minutes: Int { max(1, Int((Double(words) / Double(Page.wordsPerMinute)).rounded())) }

    /// Where each block starts, as a share of all the letters (0 … 1). A
    /// position saved on the iPhone lands on the same words on the Mac, whose
    /// lines are much longer.
    public var starts: [Double] {
        let lengths = blocks.map { Double(max(1, $0.text.count)) }
        let total = max(1, lengths.reduce(0, +))
        var out: [Double] = []
        var run = 0.0
        for l in lengths { out.append(run / total); run += l }
        return out
    }

    /// The block to show at the top for a position (0 … 1).
    public func block(at position: Double) -> Int {
        let s = starts
        guard !s.isEmpty else { return 0 }
        let p = min(max(position, 0), 1)
        return s.lastIndex(where: { $0 <= p + 0.000_1 }) ?? 0
    }
}

/// How far he has read one article (0 … 1), in its own tiny file so scrolling
/// never touches the shared list.
public struct ReadingPosition: Codable, Equatable {
    public var at: Double
    public var savedAt: Date
    public init(at: Double, savedAt: Date = Date()) { self.at = at; self.savedAt = savedAt }
}

public extension Mark {
    /// "at 40 %" — where a mark made while reading was made.
    var positionLabel: String? {
        guard let a = at else { return nil }
        return "at \(Int((min(max(a, 0), 1) * 100).rounded())) %"
    }
}

/// The offline copies and reading positions, one file each, by card id.
public struct ReadingShelf {
    public let folder: URL
    public init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func copyURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }
    private func posURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).pos.json") }

    public func read(_ id: String) -> ReadingCopy? {
        guard let data = try? Data(contentsOf: copyURL(id)),
              let c = try? JSONDecoder.watchLater.decode(ReadingCopy.self, from: data), !c.blocks.isEmpty else { return nil }
        return c
    }

    public func write(_ c: ReadingCopy) {
        guard let data = try? JSONEncoder.watchLater.encode(c) else { return }
        try? data.write(to: copyURL(c.id), options: .atomic)
    }

    public func position(_ id: String) -> Double? {
        guard let data = try? Data(contentsOf: posURL(id)),
              let p = try? JSONDecoder.watchLater.decode(ReadingPosition.self, from: data) else { return nil }
        return p.at
    }

    public func setPosition(_ id: String, _ at: Double) {
        guard let data = try? JSONEncoder.watchLater.encode(ReadingPosition(at: min(max(at, 0), 1))) else { return }
        try? data.write(to: posURL(id), options: .atomic)
    }

    /// Every saved position, by card id — for the progress lines in Read.
    public func positions() -> [String: Double] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var out: [String: Double] = [:]
        for f in files where f.lastPathComponent.hasSuffix(".pos.json") {
            let id = String(f.lastPathComponent.dropLast(".pos.json".count))
            if let p = position(id) { out[id] = p }
        }
        return out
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

    enum Tree {
        static func parse(_ html: String) -> Node {
            let root = Node("#root", [:])
            var stack: [Node] = [root]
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
                node.isJunk = junk(node)
                stack.last!.children.append(.node(node))
                if !voidTags.contains(name) && !rest.hasSuffix("/") { stack.append(node) }
            }
            if at < ns.length { stack.last!.children.append(.text(Readability.decode(ns.substring(from: at)))) }
            return root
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

        static func junk(_ n: Node) -> Bool {
            if ["article", "main", "body", "html"].contains(n.name) { return false }
            if junkTags.contains(n.name) { return true }
            if n.attrs["hidden"] != nil || n.attrs["aria-hidden"] == "true" { return true }
            if let r = n.attrs["role"], junkRoles.contains(r.lowercased()) { return true }
            if let style = n.attrs["style"]?.lowercased().replacingOccurrences(of: " ", with: ""),
               style.contains("display:none") { return true }
            let names = ((n.attrs["class"] ?? "") + " " + (n.attrs["id"] ?? "")).lowercased()
            let tokens = names.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            return tokens.contains { junkWords.contains($0) || $0.hasPrefix("comment") || $0.hasPrefix("share") }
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
