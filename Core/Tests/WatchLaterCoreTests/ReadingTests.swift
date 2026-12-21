import XCTest
@testable import WatchLaterCore

/// 0.11 Read later: the clean copy of an article, and marks made while reading.
final class ReadingTests: XCTestCase {

    /// A page with a menu, an ad, share buttons and comments around the
    /// article: only the article's own words come out, in order.
    func testTheExtractorKeepsTheArticleAndLeavesTheJunk() throws {
        let html = """
        <html><head><title>Slow bread</title><script>var x = "<p>not text</p>";</script></head>
        <body>
          <nav><a href="/">Home</a> <a href="/news">News</a></nav>
          <div class="ad-slot">Advertisement: buy the best oven money can buy, today only, while stocks last</div>
          <article>
            <header><h1>Slow bread</h1><p class="byline">By Nobody</p></header>
            <p>Bread made slowly tastes better, because the yeast has time to turn flour into flavour &amp; air.</p>
            <h2>What you need</h2>
            <ul><li>Flour, water and salt</li><li>A little yeast</li></ul>
            <blockquote><p>Time is the one ingredient you cannot buy at the shop.</p></blockquote>
            <p>Leave the dough overnight in a cool room, then shape it gently and bake it hot the next morning.</p>
            <div class="share-buttons">Share this on every network you have ever heard of, right now please</div>
          </article>
          <section id="comments"><p>Great article, I made this bread every single day for a year and loved it.</p></section>
          <footer><p>Copyright the paper, all rights reserved, every single one of them, forever and ever.</p></footer>
        </body></html>
        """
        let blocks = try XCTUnwrap(Readability.extract(html, title: "Slow bread", minWords: 20))
        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .heading, .item, .item, .quote, .paragraph])
        XCTAssertEqual(blocks[0].text, "Bread made slowly tastes better, because the yeast has time to turn flour into flavour & air.")
        XCTAssertEqual(blocks[1].text, "What you need")
        XCTAssertEqual(blocks[1].level, 2)
        XCTAssertEqual(blocks[4].text, "Time is the one ingredient you cannot buy at the shop.")
        let all = blocks.map(\.text).joined(separator: " ")
        for junk in ["Home", "Advertisement", "By Nobody", "Share this", "Great article", "Copyright", "not text"] {
            XCTAssertFalse(all.contains(junk), "\(junk) is not the article")
        }
        // Too few words is no article at all: say so rather than show a scrap.
        XCTAssertNil(Readability.extract("<p>Subscribe to read the rest of this story.</p>"))
    }

    /// A mark made while reading keeps its place ("at 40 %"); a mark from an
    /// older file has none and still reads.
    func testReadingMarksDecodeOldAndNew() throws {
        let old = #"{"id":"m1","seconds":null,"text":"a thought","createdAt":"2026-09-01T10:00:00Z"}"#
        let a = try JSONDecoder.watchLater.decode(Mark.self, from: Data(old.utf8))
        XCTAssertNil(a.at)
        XCTAssertNil(a.positionLabel)

        let new = Mark(seconds: nil, text: "a quote", at: 0.4)
        let b = try JSONDecoder.watchLater.decode(Mark.self, from: JSONEncoder.watchLater.encode(new))
        XCTAssertEqual(b.at, 0.4)
        XCTAssertEqual(b.positionLabel, "at 40 %")

        // The same place lands on the same words, whatever the screen width.
        let copy = ReadingCopy(id: "x", url: "u", blocks: [ReadBlock(.paragraph, String(repeating: "a", count: 60)),
                                                           ReadBlock(.paragraph, String(repeating: "b", count: 40))])
        XCTAssertEqual(copy.block(at: 0.4), 0)
        XCTAssertEqual(copy.block(at: 0.6), 1)
    }

    // MARK: 0.11 review fixes

    /// Finding 1: one measure. A place turned into "this block, this far down
    /// it" and back is the same place, so opening and closing never moves it.
    func testAPlaceSurvivesTheRoundTrip() {
        let copy = ReadingCopy(id: "x", url: "u", blocks: [ReadBlock(.paragraph, String(repeating: "a", count: 60)),
                                                           ReadBlock(.heading, "bb"),
                                                           ReadBlock(.paragraph, String(repeating: "c", count: 38))])
        for p in [0.0, 0.1, 0.33, 0.6, 0.61, 0.62, 0.9, 1.0] {
            let back = copy.place(block: copy.block(at: p), fraction: copy.fraction(at: p))
            XCTAssertEqual(back, p, accuracy: 0.000_01, "\(p) comes back as itself")
        }
        // The top of block 2 is where block 2 starts.
        XCTAssertEqual(copy.place(block: 2, fraction: 0), copy.starts[2], accuracy: 0.000_01)
    }

    /// Finding 6: a wrapper whose class or id holds a junk word ("layout
    /// with-sidebar", "nav-wrapper", "commentary-article", an ASP.NET form) is
    /// not junk when it holds the article; real comments and small sidebars are.
    func testAWrapperNamedLikeJunkKeepsItsArticle() throws {
        let para = "The harbour was quiet that morning, and the boats lay still on water as flat as glass, waiting for wind."
        let body = (1...8).map { "<p>\($0). \(para)</p>" }.joined()
        let comment = "<p>I loved this piece and read it twice, it reminded me of summers by the sea long ago, thank you.</p>"
        let html = """
        <html><body><form id="aspnetForm"><div class="layout with-sidebar"><div id="nav-wrapper">
          <div class="commentary-article">\(body)</div>
          <div class="sidebar"><p>Teaser: ten other stories you might enjoy reading today.</p></div>
          <div id="comments">\(String(repeating: comment, count: 8))</div>
        </div></div></form></body></html>
        """
        let blocks = try XCTUnwrap(Readability.extract(html, minWords: 60))
        let all = blocks.map(\.text).joined(separator: " ")
        XCTAssertEqual(blocks.count, 8, "all eight paragraphs of the article")
        XCTAssertTrue(all.contains("8. The harbour"))
        XCTAssertFalse(all.contains("Teaser"), "a small sidebar stays junk")
        XCTAssertFalse(all.contains("I loved this piece"), "comments stay junk")

        // A 600-letter "related" box inside the article is not a wrapper: it stays out.
        let related = "<div class=\"related\">" + (1...6).map { "<p>Related \($0): another story about boats, harbours and the open sea, well worth a long look this weekend.</p>" }.joined() + "</div>"
        let withRelated = "<html><body><article>\(body)\(related)</article></body></html>"
        let kept = try XCTUnwrap(Readability.extract(withRelated, minWords: 60)).map(\.text).joined(separator: " ")
        XCTAssertTrue(kept.contains("8. The harbour"))
        XCTAssertFalse(kept.contains("Related 1"), "the related box is left out")

        // Round 3: a box named like junk inside the article that holds real writing
        // ("sidebar-note") is part of the article; the related box still is not.
        let note = "<div class=\"sidebar-note\">" + (1...6).map { "<p>Note \($0): the old harbour master kept a log of every boat that came in, with the weather and the catch.</p>" }.joined() + "</div>"
        let withNote = "<html><body><article>\(body)\(note)\(related)</article></body></html>"
        let inNote = try XCTUnwrap(Readability.extract(withNote, minWords: 60)).map(\.text).joined(separator: " ")
        XCTAssertTrue(inNote.contains("Note 6: the old harbour master"), "the note box belongs to the article")
        XCTAssertFalse(inNote.contains("Related 1"), "the related box stays out")
    }

    /// Round 2: two devices wrote at once — the later place wins, and every
    /// mark's place is kept.
    func testConflictVersionsMerge() {
        let a = ReadingPosition(at: 0.2, savedAt: Date(timeIntervalSince1970: 1_000))
        let b = ReadingPosition(at: 0.6, savedAt: Date(timeIntervalSince1970: 2_000))
        XCTAssertEqual(ReadingPosition.merged([a, b]), b)
        XCTAssertEqual(ReadingPosition.merged([b, a]), b)
        XCTAssertNil(ReadingPosition.merged([]))
        // Round 3: only versions that read are settled; a current file that does
        // not read is never written over.
        let good = try! JSONEncoder.watchLater.encode(b), cur = try! JSONEncoder.watchLater.encode(a)
        let plan: (write: ReadingPosition?, settle: [Int]) =
            ReadingShelf.settlePlan(current: cur, versions: [Data("garbage".utf8), good, nil], merge: ReadingPosition.merged)
        XCTAssertEqual(plan.write, b)
        XCTAssertEqual(plan.settle, [0, 1], "0.12: a version that does not read is removed; one not here yet waits")
        let broken: (write: ReadingPosition?, settle: [Int]) =
            ReadingShelf.settlePlan(current: Data("{".utf8), versions: [good], merge: ReadingPosition.merged)
        XCTAssertEqual(broken.write, b, "0.12: a current file that does not read gives way to a version that does")
        XCTAssertEqual(broken.settle, [0])
        let nothing: (write: ReadingPosition?, settle: [Int]) =
            ReadingShelf.settlePlan(current: Data("{".utf8), versions: [Data("x".utf8)], merge: ReadingPosition.merged)
        XCTAssertNil(nothing.write, "nothing reads: nothing written or removed")
        XCTAssertEqual(nothing.settle, [])
        XCTAssertEqual(ReadingShelf.mergedMarks([["m1": 0.1, "m2": 0.5], ["m2": 0.9, "m3": 0.7]]),
                       ["m1": 0.1, "m2": 0.5, "m3": 0.7])
    }

    /// Finding 8: the page's own character set — Swedish letters survive.
    func testSwedishLettersSurviveEveryCharset() {
        let words = "Smörgåsbord är gött, sa Åsa i Örebro"
        let latin = "<html><head><meta charset=\"iso-8859-1\"></head><body><p>\(words)</p></body></html>"
        let latinData = latin.data(using: .isoLatin1)!
        XCTAssertTrue(Readability.text(latinData, encodingName: nil).contains(words), "from <meta charset>")
        let plain = "<p>\(words)</p>"
        XCTAssertTrue(Readability.text(plain.data(using: .isoLatin1)!, encodingName: "ISO-8859-1").contains(words),
                      "from the server's word")
        XCTAssertTrue(Readability.text(Data(plain.utf8), encodingName: nil).contains(words), "plain UTF-8")
        XCTAssertTrue(Readability.text(plain.data(using: .isoLatin1)!, encodingName: nil).contains(words),
                      "no word at all: Latin-1 as the last resort")
        // UTF-8 cut in the middle of a letter (a capped download) stays UTF-8.
        var cut = Data((plain + plain).utf8); cut.removeLast(7)
        XCTAssertTrue(Readability.text(cut + Data([0xC3]), encodingName: nil).contains(words))
    }

    /// Finding 10: 10,000 unclosed tags do not overflow the stack.
    func testDeeplyNestedBrokenHTMLDoesNotCrash() throws {
        let html = "<p>" + String(repeating: "<span>word ", count: 10_000) + "</p>"
        let blocks = try XCTUnwrap(Readability.extract(html))
        XCTAssertEqual(blocks.reduce(0) { $0 + Readability.words($1.text) }, 10_000, "every word kept")
    }

    /// Finding 12: marks sort in one total order — by time, then by place in
    /// the text, then plain ones by when written — whatever order they come in.
    func testMarksSortInOneOrder() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let marks = [Mark(id: "plain-late", seconds: nil, text: "", createdAt: t0.addingTimeInterval(60)),
                     Mark(id: "at-60", seconds: nil, text: "", createdAt: t0, at: 0.6),
                     Mark(id: "plain-early", seconds: nil, text: "", createdAt: t0),
                     Mark(id: "at-20", seconds: nil, text: "", createdAt: t0.addingTimeInterval(90), at: 0.2),
                     Mark(id: "timed", seconds: 30, text: "", createdAt: t0.addingTimeInterval(120))]
        var v = Video(videoId: nil, url: "u", title: "t", kind: .article)
        let want = ["timed", "at-20", "at-60", "plain-early", "plain-late"]
        for _ in 0..<20 {
            v.marks = marks.shuffled()
            XCTAssertEqual(v.sortedMarks.map(\.id), want)
        }
    }

    /// Finding 4: an older app re-writes the list without `at`; the side file
    /// puts the places back, and a place the list has is kept.
    func testMarkPlacesComeBackFromTheSideFile() throws {
        var v = Video(videoId: nil, url: "u", title: "t", kind: .article)
        v.id = "card"
        v.marks = [Mark(id: "lost", seconds: nil, text: "a"), Mark(id: "kept", seconds: nil, text: "b", at: 0.3),
                   Mark(id: "plain", seconds: nil, text: "c")]
        let lib = Library(items: [v]).withPlaces(["card": ["lost": 0.4, "kept": 0.9]])
        XCTAssertEqual(lib.items[0].marks.map(\.at), [0.4, 0.3, nil])

        // The side file itself, and everything going when the card is gone.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("reading-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let shelf = ReadingShelf(folder: dir)
        shelf.setMarkPlace("card", mark: "lost", at: 0.4)
        shelf.write(ReadingCopy(id: "card", url: "u", blocks: [ReadBlock(.paragraph, "words")]))
        let older = Date(timeIntervalSince1970: 1_000), newer = Date(timeIntervalSince1970: 2_000)
        shelf.setPosition("card", ReadingPosition(at: 0.7, savedAt: newer))
        let kept = shelf.setPosition("card", ReadingPosition(at: 0.1, savedAt: older))
        XCTAssertEqual(kept?.at, 0.7, "an older place never covers a newer one")
        XCTAssertEqual(shelf.allMarkPlaces(), ["card": ["lost": 0.4]])
        XCTAssertEqual(shelf.positions()["card"]?.at, 0.7)
        shelf.remove("card")
        XCTAssertNil(shelf.read("card"))
        XCTAssertTrue(shelf.positions().isEmpty)
        XCTAssertTrue(shelf.allMarkPlaces().isEmpty)
    }
}
