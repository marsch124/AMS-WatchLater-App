import XCTest
@testable import WatchLaterCore

/// 0.12: reading time, the "Under 5 min" filter, quotes as thoughts, and when
/// a copy that could not be made is tried again.
final class ShortReadsTests: XCTestCase {

    func testReadingTimeIsWordsOver220RoundedUpAtLeastOne() {
        XCTAssertEqual(ReadTime.minutes(words: 0), 1)
        XCTAssertEqual(ReadTime.minutes(words: 1), 1)
        XCTAssertEqual(ReadTime.minutes(words: 220), 1)
        XCTAssertEqual(ReadTime.minutes(words: 221), 2)
        XCTAssertEqual(ReadTime.minutes(words: 1_100), 5)
        XCTAssertEqual(ReadTime.minutes(words: 1_101), 6)
        XCTAssertEqual(ReadTime.label(words: 1_300), "6 min")
        XCTAssertNil(ReadTime.label(words: nil), "no copy: no time at all")
        // The count is kept in the copy; an old copy without it is counted.
        let c = ReadingCopy(id: "a", url: "u", blocks: [ReadBlock(.paragraph, "one two three")])
        XCTAssertEqual(c.wordCount, 3)
        var old = c; old.wordCount = nil
        XCTAssertEqual(old.words, 3)
    }

    func testUnderFiveMinutesNeedsACopyOfFiveMinutesOrLess() {
        func card(_ id: String) -> Video {
            var v = Video(videoId: nil, url: "https://example.com/\(id)", title: id, kind: .article)
            v.id = id
            return v
        }
        let cards = [card("short"), card("edge"), card("long"), card("nocopy")]
        let words = ["short": 300, "edge": 1_100, "long": 1_101]
        XCTAssertEqual(ReadTime.short(cards, words: words).map(\.id), ["short", "edge"])
    }

    func testAQuoteIsCurlyQuotedAndCutOnAWord() {
        XCTAssertEqual(Quote.thought(from: "  Sleep is  a kind\nof work. "), "“Sleep is a kind of work.”")
        let long = Array(repeating: "steady", count: 200).joined(separator: " ")   // 1 399 letters
        let q = Quote.thought(from: long)
        XCTAssertTrue(q.hasPrefix("“steady "))
        XCTAssertTrue(q.hasSuffix("steady…”"), "cut on a word, then …")
        XCTAssertLessThanOrEqual(q.count, Quote.limit + 3)
        XCTAssertGreaterThan(q.count, Quote.limit - 10)
    }

    func testAFailedCopyWaitsAnHourAndAPageWithoutTextADay() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(CopyRetry.isDue(nil, now: t0), "never tried: now")
        let offline = CopyTry(at: t0, outcome: .noPage)
        XCTAssertFalse(CopyRetry.isDue(offline, now: t0.addingTimeInterval(59 * 60)))
        XCTAssertTrue(CopyRetry.isDue(offline, now: t0.addingTimeInterval(60 * 60)))
        let noText = CopyTry(at: t0, outcome: .noText)
        XCTAssertFalse(CopyRetry.isDue(noText, now: t0.addingTimeInterval(23 * 3_600)))
        XCTAssertTrue(CopyRetry.isDue(noText, now: t0.addingTimeInterval(24 * 3_600)))
        XCTAssertEqual(CopyRetry.nextDue(["a": offline, "b": noText]), t0.addingTimeInterval(3_600))
        // The clock was set back: the card is not locked out for ever.
        XCTAssertTrue(CopyRetry.isDue(offline, now: t0.addingTimeInterval(-86_400)))
    }

    func testOneReadingTimePerArticleAndNoSumWithGaps() {
        var a = Video(videoId: nil, url: "https://example.com/a", title: "a", kind: .article); a.id = "a"
        var b = Video(videoId: nil, url: "https://example.com/b", title: "b", kind: .article); b.id = "b"
        var v = Video(videoId: "x", url: "https://youtu.be/x", title: "v", seconds: 600); v.id = "v"
        let words = ["a": 500, "v": 5_000]
        XCTAssertEqual(ReadTime.articleMinutes(a, words: words), 3)
        XCTAssertNil(ReadTime.articleMinutes(b, words: words), "no copy: no time")
        XCTAssertNil(ReadTime.articleMinutes(v, words: words), "a video keeps its play length")
        XCTAssertNil(ReadTime.totalMinutes([a, b], words: words), "one without a copy: count only")
        XCTAssertEqual(ReadTime.totalMinutes([a], words: words), 3)
        XCTAssertEqual(ReadTime.totalMinutes([a, b], words: words, noCopyPossible: ["b"]), 3,
                       "a page with no clean text does not hide the others' minutes")
        XCTAssertNil(ReadTime.totalMinutes([b], words: words, noCopyPossible: ["b"]))
    }

    func testTwoCopiesOfOneCardKeepTheFullerThenTheNewer() {
        let t0 = Date(timeIntervalSince1970: 0)
        let teaser = ReadingCopy(id: "a", url: "u", blocks: [ReadBlock(.paragraph, "subscribe to read")], fetchedAt: t0.addingTimeInterval(9))
        let full = ReadingCopy(id: "a", url: "u", blocks: [ReadBlock(.paragraph, "the whole article is here today")], fetchedAt: t0)
        XCTAssertEqual(ReadingCopy.best([teaser, full]), full)
        let newer = ReadingCopy(id: "a", url: "u", blocks: full.blocks, fetchedAt: t0.addingTimeInterval(5))
        XCTAssertEqual(ReadingCopy.best([full, newer]), newer)
    }

    func testAnotherDeviceWaitsTenMinutesAfterTheSave() {
        let saved = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(CopyRetry.mayMake(savedAt: saved, savedHere: true, now: saved))
        XCTAssertFalse(CopyRetry.mayMake(savedAt: saved, savedHere: false, now: saved.addingTimeInterval(9 * 60)))
        XCTAssertTrue(CopyRetry.mayMake(savedAt: saved, savedHere: false, now: saved.addingTimeInterval(10 * 60)))
    }

    func testOfflineOrInterruptedTriesAreNotCounted() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertNil(CopyRetry.record(.noPage, online: false, interrupted: false, now: now))
        XCTAssertNil(CopyRetry.record(.noPage, online: true, interrupted: true, now: now))
        XCTAssertEqual(CopyRetry.record(.noText, online: true, interrupted: false, now: now), CopyTry(at: now, outcome: .noText))
    }
}
