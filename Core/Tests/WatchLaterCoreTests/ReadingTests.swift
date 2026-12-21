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
}
