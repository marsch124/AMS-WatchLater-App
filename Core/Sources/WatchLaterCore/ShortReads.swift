import Foundation

// MARK: - 0.12: short reads, copies made at save time, quotes as thoughts
//
// Pure rules, tested without the network or a clock: how long a clean copy
// takes to read, which cards count as short, when a copy that could not be
// made is tried again, and how a paragraph becomes a quoted thought.

/// How long a clean copy takes to read: its words ÷ 220, rounded up, never
/// under one minute. Shown only once the copy exists — never "0 min" or "?".
public enum ReadTime {
    public static let wordsPerMinute = 220
    /// "Under 5 min" keeps the cards that take this long or less.
    public static let shortMinutes = 5

    public static func minutes(words: Int) -> Int {
        max(1, (max(0, words) + wordsPerMinute - 1) / wordsPerMinute)
    }

    /// "6 min" — nil when there is no copy (no word count) yet.
    public static func label(words: Int?) -> String? {
        words.map { "\(minutes(words: $0)) min" }
    }

    /// A short read: the copy exists and takes 5 minutes or less.
    public static func isShort(words: Int?) -> Bool {
        guard let w = words else { return false }
        return minutes(words: w) <= shortMinutes
    }

    /// The "Under 5 min" filter: `words` holds the counted copies, by card id.
    public static func short(_ items: [Video], words: [String: Int]) -> [Video] {
        items.filter { isShort(words: words[$0.id]) }
    }
}

/// One try to make a card's clean copy in the background that did not work.
/// Kept on this device only (UserDefaults), never in the shared list.
public struct CopyTry: Codable, Equatable, Sendable {
    public enum Outcome: String, Codable, Sendable {
        /// No connection, a time-out, or the page did not answer.
        case noPage
        /// The page answered but has no clean text — "Open the page".
        case noText
    }
    public var at: Date
    public var outcome: Outcome
    public init(at: Date, outcome: Outcome) { self.at = at; self.outcome = outcome }
}

/// When a copy that could not be made is tried again: a page that did not
/// load after an hour, a page with no clean text after a day. Never sooner, so
/// no card is ever tried in a tight loop.
public enum CopyRetry {
    public static let afterNoPage: TimeInterval = 60 * 60
    public static let afterNoText: TimeInterval = 24 * 60 * 60

    public static func wait(_ outcome: CopyTry.Outcome) -> TimeInterval {
        outcome == .noText ? afterNoText : afterNoPage
    }

    /// When this card may be tried again (nil: never tried — now).
    public static func dueAt(_ last: CopyTry?) -> Date? {
        last.map { $0.at.addingTimeInterval(wait($0.outcome)) }
    }

    /// May the card be tried `now`? A last try dated in the future (the
    /// clock was set back) does not lock the card out forever.
    public static func isDue(_ last: CopyTry?, now: Date) -> Bool {
        guard let last, let due = dueAt(last) else { return true }
        if last.at > now.addingTimeInterval(60) { return true }
        return now >= due
    }

    /// The soonest moment any of these cards may be tried again.
    public static func nextDue(_ tries: [String: CopyTry]) -> Date? {
        tries.values.compactMap { dueAt($0) }.min()
    }
}

/// A paragraph kept as a thought: in curly quotes, cut at about 600 letters on
/// a word boundary, ending with "…". The quote lives in the mark's own text,
/// so 0.10 and 0.11 devices keep it as it is.
public enum Quote {
    public static let limit = 600

    public static func thought(from paragraph: String, limit: Int = Quote.limit) -> String {
        let flat = paragraph.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard flat.count > limit else { return "“\(flat)”" }
        let head = String(flat.prefix(limit))
        var cut = head
        // Back to the last space, unless that throws away most of the text (one huge word).
        if let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) >= limit / 2 {
            cut = String(head[..<space])
        }
        while let last = cut.last, ",;:—–-([{\"'“‘".contains(last) || last.isWhitespace { cut.removeLast() }
        return "“\(cut)…”"
    }
}
