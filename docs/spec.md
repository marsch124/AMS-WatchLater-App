# AMS WatchLater — specification

This file is the app's written description. How it works inside the app is short (pictures + one-sentence lines); every detail lives here.

## Version 0.12 (21 Dec 2026) — copies at save time, short reads, quotes as thoughts

His picks (21 Dec 2026): all three of the Read later follow-ups.

### 1. The clean copy is made at save time
- Every card on the Read tab (live, not done) without a clean copy gets one made by the app, without being opened: a card saved in the app (Add, the paste box, Raycast's link), one from the share extension (taken in from the inbox, or written by it into the list), and one saved on the other device (found when the list changes or the app comes to the front).
- **Which device makes it**: the device that saved the card makes its copy at once — cards added through `Store.addOne` (by card id), and links the share extension on this device saved into the iCloud list (it notes each link in `saved-here.txt` in the app group, written with a file coordinator; the app reads and empties it, coordinated, on every `reload`). Both are kept in `savedHere` (UserDefaults `wl-saved-here`, this device only, entries dropped after a day), so quitting the app loses none. Any other device waits until **10 minutes after the card's `savedAt`** (Core `CopyRetry.mayMake`), so the saving device's copy normally arrives through iCloud first — this also covers the old cards after an update from 0.11.
- **Waiting at the start**: with iCloud, no copy is made before iCloud has listed the `Reading/` folder (a second `NSMetadataQuery`, path `*/Reading/*`): at once when the listing holds a copy file (`<id>.json` — not `.pos.json`, `.marks.json` or `.prev.json`), else 30 s after the first listing (`cloudListed`); then that query stops. Without iCloud there is nothing to wait for. And the maker's first fetch waits **2 minutes after launch** (`Store.makerStartDelay`), so the other device's copies can arrive first — except for a card saved on this device with no copy file and a try that is due, which is copied at once. The end of the wait has its own wake (`startWake`), never cancelled by the maker, so older cards from other devices are copied when the 2 minutes are over.
- When it runs: at launch, every time the app comes to the front, whenever a Read card the app has not seen before appears in the list (`Store.take` compares the open Read ids with `seenReadIDs`), when iCloud's listing arrives, and when a Wi-Fi connection comes back. Never in a test run (`-uiTesting` is offline).
- **One at a time**, newest first, with a 1 s pause between pages (`Store.runMaker`). Before each card it looks at the shelf off the main thread: a copy file already there — even one that does not read — or one still in iCloud, is never made again.
- **The same path as opening** a card: `Store.makeCopy`. The fetch, the cleaning (`Readability.extract`) and the word count all run off the main thread inside `Store.within(15 s)`; only the result comes back. While a copy (not "Make a new copy") is being made for a card, a second such ask — the page opening, or the maker — waits for that same fetch and write (`copyJobs`): never two fetches or two writes for one card. "Make a new copy" always fetches anew and replaces the copy.
- **Writes**: on the reading queue (`ReadingShelf.queue`), coordinated. The maker writes with `ReadingShelf.writeIfMissing`: nothing when a copy file is there (readable or not) or still only in iCloud. Opening a card may also replace a file that is there but does not read (`replacingUnreadable`), since the page then had nothing to show. Only **Make a new copy** and its Undo replace a readable copy (`ReadingShelf.write`). `writeCopy` answers whether the file was written. Fetched but not written: if a copy file is there now (the other device's), that is no failure and the card's try is cleared; otherwise it counts as a failed try (once an hour), so it is never fetched again in a loop. Whenever the maker finds a copy file for a card, the card's failed try is cleared. **Undo** after "Make a new copy" shows the old copy and drops the spare only after the old copy is written back (`restoreCopy` answers); if the write fails the new copy stays on screen and a message says "Undo did not work — the new copy stays".
- **Conflict versions** of any reading file (places, mark places, copies) are settled in one coordinated write: every version that reads, and the current file if it reads, are merged; versions that are there but do not read are removed; versions not downloaded yet are left for later. A current file that does not read is replaced by the merge of the versions that do; when nothing reads, nothing is written or removed (`ReadingShelf.settlePlan`).
- **Two copies at once** (two devices, or a new phone, before the 10 minutes were enough): iCloud keeps both as conflict versions. The next look at the words settles them the way places and marks are settled — in one coordinated write the version that decodes and has the **most words** stays (equal words: the **newest** `fetchedAt`), the others are removed (`ReadingCopy.best`, `ReadingShelf.settleConflicts`).
- **Data use**: the maker's fetches have `allowsExpensiveNetworkAccess = false` and `allowsConstrainedNetworkAccess = false` (`YouTubeClient.html(wifiOnly:)`): Wi-Fi (or Ethernet) only — never mobile data or a hotspot, never in Low Data Mode. Opening a card still fetches on any connection — also when it joined a Wi-Fi-only fetch of the maker that did not get the page: it then fetches again on any network. `online` and `cheapNetwork` are published, so the "5 min or less" sentence follows the connection.
- **Offline**: `NWPathMonitor` watches the connection (`online`, `cheapNetwork` = connected and neither expensive nor constrained). Without such a connection the maker does not try at all and counts no failures; it wakes when one comes back.
- **Retry rules** (Core `CopyRetry`, pure functions of the last try and the clock):
  - the page did not load (no answer, a time-out): tried again at most **once an hour** per card (`CopyTry.Outcome.noPage`);
  - the page has no clean text (the reading page offers "Open the page"): at most **once a day** (`.noText`);
  - a try while offline, or one cut off because the app left the front (suspension), is not counted (`CopyRetry.record` gives nothing);
  - a try dated more than a minute in the future (the clock was set back) does not lock the card out;
  - each card is tried at most once per run, so there is never a tight loop; while the app is in front, the maker wakes by itself when the next failed card is due, or when a card from the other device reaches its 10 minutes (at least 60 s later).
  - Failed tries are kept on this device only, in UserDefaults (`wl-copy-tries`, card id → time and outcome), never in the shared list; cards no longer on the list are dropped from it. Opening a card that then gets its copy clears its try.
- **Stops when the app leaves the front**: on the iPhone from the scene phase, on the Mac from `NSApplication.didResignActiveNotification` (and starts on `didBecomeActive`). No new card is started and the wake-up is cancelled. A copy already fetched is still written: on the iPhone its write runs inside background time (`Store.backgroundTime`, `beginBackgroundTask`), the same way the reading place is flushed.

### 2. Short reads
- **Reading time** = the words in the clean copy ÷ **220**, **rounded up**, at least **1 min** (Core `ReadTime.minutes`). Words are runs of letters between spaces (`Readability.words`). Before 0.12 it was 230 words a minute, rounded to the nearest, and the row used the page's own estimate taken at save time.
- **One function** for an article's time everywhere: `ReadTime.articleMinutes` — the copy's minutes, or nil without a copy. Used by the Read rows, the reading page's meta line, the Library/Find row badge and card badge ("6 min"), and Settings › To read. Videos and podcasts keep their play length. An article without a copy shows no time and no "How long?" (that is for things that play).
- **Totals**: Read's heading ("N · M min") and Settings › To read add up the minutes of the articles that have a copy. They show only when every article has its copy — not counting those whose page has no clean text (tried here, `Store.noCopyPossible`), which never will; otherwise only the count "N" (`ReadTime.totalMinutes`).
- **The word cache**: the count is worked out once, off the main thread, when the copy is made, and kept inside the copy file (`ReadingCopy.wordCount`, JSON key `wordCount`; 0.11 ignores it). The app keeps a small index on this device (UserDefaults `wl-read-words`: card id → words and the copy file's date), so a row never opens a copy to draw. `Store.refreshReadWords` (launch, coming to the front, the Read tab showing, a new Read card) looks at each Read card's copy off the main thread: unchanged date → nothing read; changed or never counted (a copy made by 0.11, or by the other device) → the copy is read once and its count taken (`ReadingShelf.wordLook`, which settles copy conflicts first); only in iCloud → its download is started and the old count kept. A copy written here updates the index at once. A look that began before a copy was written here does not undo that write's count; a refresh asked for while a look runs is run again right after it.
- **Each Read row** shows it with the other facts: "site · 6 min" — only when the copy exists. No copy: no time at all (never "0 min" or "?").
- **Filters** under the heading, styled like the Library's pills: **All** (`wl-read-all`) and **5 min or less** (`wl-read-short`). It shows the cards whose copy exists and takes 5 minutes or less (`ReadTime.short`, `<=`). Shown whenever something is waiting to be read; the choice is not remembered between launches.
- **Empty "5 min or less"** (`wl-read-short-empty`), one sentence why (`Store.shortEmptyReason`): when some card has no copy yet and is still worth waiting for (not one whose page has no clean text) — offline: "Copies are made when you are online"; a copy in iCloud not yet on this device: "Some copies are still coming from iCloud" (while the app is in front the copies are looked at again every 30 s until none is left, so the sentence clears); on mobile data or Low Data Mode: "Copies are made on Wi-Fi"; else "No short reads yet — copies are still being made". Otherwise "No reads of 5 minutes or less". Under it: "All shows every article."

### 3. Quote a paragraph as a thought
- On the reading page, press and hold a paragraph (iPhone) or right-click it (Mac): a menu with **Keep as a thought** (`wl-reader-quote`). Paragraphs, list items and quotes have it; headings do not. On the Mac the menu also has **Copy paragraph** (`wl-reader-copy`), and the text has no mouse selection there (`.textSelection` is iPhone only), so the right-click always opens this menu, not the system's. On the iPhone the text stays selectable.
- The screen says it: under the progress line on the iPhone, "Or hold a paragraph to quote it" (`wl-reader-quote-hint`); on the Mac, under the Keep box, "Or right-click a paragraph to quote it". Shown only with a clean copy.
- It fills the thought box with the paragraph in curly quotes, “…” — or, when a thought is already being written there, adds the quote under it on a new line (the draft is never replaced) — and opens the existing thought editor so the quote can be trimmed or a thought added after it: on the iPhone the bar at the bottom, on the Mac the "Keep a quote or a thought" box. On the Mac that box then says "Kept at N % — where the paragraph starts". The wide Mac box always has a Cancel for an article (`wl-mark-cancel`); its Escape shortcut works only while the thought box has the focus, so Escape in Tags or Notes never wipes a thought. The iPhone/iPad box shows Cancel only while quoting, as before.
- **The article thought box** (`ItemView.thoughtBox`) grows with its words: up to 3 lines, 8 on the iPhone and 10 on the Mac while quoting. iPhone: a vertical text field (one axis always, only the line limit changes, so it keeps its focus) whose key says "return" (`.submitLabel(.return)`) and starts a new line. Mac: a text editor of fixed height (lines × 18 pt + 10 pt: 3 lines, 8 with a quote — a Mac editor does not report its words' height), Escape cancels it (`onExitCommand`, only while it has the focus), Return is a new line, **⌘Return keeps** the thought only while the box has the focus, and only then does the Keep button show "⌘↩" inside it (his rules: Enter never saves in a note box; keys inside buttons). Keep (`wl-reader-keep-save` / `wl-mark-add`) saves on both.
- A video's "Mark a moment" box is unchanged: one line, Return marks.
- The place (`Mark.at`) is where the paragraph starts — the same measure as everywhere (`ReadingCopy.starts`, a share of the letters), not where the screen is.
- **Cut**: white space is folded to single spaces; a paragraph over **600** letters is cut at the last space before letter 600 (unless that would drop more than half — one huge word), trailing commas, dashes and opening quotes are taken off, and it ends with "…" inside the closing quote (Core `Quote.thought`).
- Keep (`wl-reader-keep-save` / `wl-mark-add`) saves it like any thought ("Kept at 35 %"). **Cancel** does exactly what Cancel does for "Keep a thought": the box closes (`keeping` is reset), its words are dropped and nothing is kept. Keep resets it the same way.
- The quote is stored inside the mark's own `text` — no new field — so 0.10 and 0.11 devices show and keep it.

### Tests and guide
- Core `ShortReadsTests`: reading-time rounding (220 → 1, 221 → 2, 1 101 → 6, nothing without a copy), the 5 min or less filter (1 100 words is 5 min and in; 1 101 out; no copy out), quote cutting with curly quotes, retry timing with an injected clock (an hour, a day, the clock set back), one reading time per article and no total with gaps, the copy-conflict pick (most words, then newest), the other device's 10 minutes, and offline or interrupted tries not counted.
- UI test 13 `testReadTabHasShortReadFilters`: the Read tab shows `wl-read-short` and `wl-read-all`.
- Demo data: "How bread rises" carries a stored count of 1 300 words (it stands for a long guide), so the seeded list shows "6 min" beside two short reads; "A cabin at the edge of the map" has no copy, so the heading shows only "4".
- How it works, Read part: 7 numbered lines (1 the filters, 2 a row with its time, 3 the progress line, 4 the clean text, 5 "at 35 %", 6 Keep a thought, 7 Done reading) and lines on copies made by themselves (Wi-Fi) and Keep as a thought; the picture re-taken (day and night).
- Signs in this app: 21 (was 20) — new: "6 min", the reading time of the clean copy.

## Version 0.11 (21 Dec 2026) — Read later

His ask (21 Dec 2026): "add read later somehow", with AMS Reading Companion in mind. His pick: read later lives in Watch Later; Reading Companion stays books only.

### Where things are
- A sixth tab, **Read** (`AppTab.read`, between Watch and Library), for articles and pages. Tabs now: Watch, Read, Library, Topics, Find, Settings.
- Colour `TabTheme.read`, indigo: accent #4a4fb3 (night #9da3f2), soft #e6e7f8 (night #25273f), ink #31358a (night #c3c6f8). No other tab or mark uses indigo. Tab icon `GlyphArt.read`: a page with a folded corner and three lines of writing (hand-drawn, like the other tab icons).
- The split is by kind; nothing is moved in the file: `Library.watching` = videos and podcasts (`ItemKind.isTimed`) → Watch; `Library.reading` = articles and pages (`isReading`) → Read. An older list opens in 0.11 with its articles already in Read.
- Watch uses only `watching` for everything: the list, the tally, 5 min / 20 min / An hour, Shorts, Together, tags, kind pills and Plan an evening. Its empty text: "Save a video or a podcast with Add, or share one to WatchLater. Articles go to Read."
- Tab badges: the open count of each half — `tab-watch-badge` on Watch, `tab-read-badge` on Read.
- Library, Topics and Find are unchanged and still hold both halves.

### The Read list
- Heading "Read" (`wl-screen-read`) with "N · M min" (`wl-read-tally`): the open articles and the sum of their known reading times.
- Rows (`ReadRow`, `wl-open-<id>`): picture 96 × 64 pt, title (2 lines at most), "site · N min read" (the page's host when the site is unknown; since 0.12 "site · N min", from the clean copy, nothing without one), and the knowledge line ("2 kept · notes"; videos keep "2 marks").
- Once he has read more than 1 %: a 3 pt progress line (track in the tab's soft colour, the read part in full colour) and "40 % read"; from 99.5 % it says "Read to the end". Id `wl-read-progress-<id>`.
- Press and hold (right-click on the Mac): Done reading, Remove.
- Empty: "Nothing to read." (`wl-read-empty`). Its own Add button (`wl-read-add`) opens the same Add sheet in indigo; the link's kind decides where it lands (an article in Read, a video in Watch).

### The reading page
- An article or page opens as `ItemView` in reading form; videos and podcasts are unchanged.
- **Narrow** (below 960 pt: the iPhone and a narrow Mac window, marker `wl-layout-reader`): one column at most 680 pt wide (`ItemView.readingWidth`, about 75 letters a line), centred: top bar, the title (title style, bold, in the tab's ink, `wl-item-title`), "site · N min read · age" (since 0.12 "site · N min · age", the same time as the row), "Open the page" (`wl-reader-original`, only when there is a clean copy), the text, then (in the Library) the done row, the kept thoughts, Notes, Connected and Tags.
- The bar at the bottom of the narrow page: the progress line with "N %" (`wl-reader-progress`, read aloud as "Read N percent"), **Keep a thought** (pencil + words, `wl-reader-keep`) and the full-colour **Done reading** (`wl-reader-done`); in the Library it says "In the Library" instead of Done reading.
- **Wide** (960 pt and more, the Mac's big window, marker `wl-layout-reader-wide`): top bar and progress line across the top; the text on the left, at most 680 pt wide and centred in its column (28 pt each side); a 1 pt line; a 380 pt column on the right with Done reading (or "In the Library since …" and Mark as unread), "Keep a quote or a thought" with "Kept at N % — where you are reading" under it, the kept thoughts, Notes, Connected and Tags.
- The text: headings (level 1–2 title 2 bold, deeper title 3 semibold), paragraphs (body, 5 pt line spacing), list items (number or bullet in the tab colour), quotes (italic with a 3 pt bar in the tab colour). Apple's text styles, so it follows the text size set on the device. The text can be selected and copied. Id `wl-reader-text`.
- The meta line uses the card's own reading time first, so the row and the page never disagree; only a card without one shows the copy's (230 words a minute, at least 1).

### The clean copy (offline)
- Made the first time the article is opened (not when it is saved), while the page shows "Making a clean copy of the page…" (`wl-reader-loading`).
- The page is fetched (`YouTubeClient.html`) and must arrive within **15 seconds** (`Store.within(15, …)`); the extraction runs off the main thread.
- The extractor (`Readability.extract`, Core): takes `<article>` (the one with the most paragraph text), else `<main>`, else the element holding the densest run of paragraphs. Leaves out whole elements that are never the article — nav, footer, aside, form, button, header, figure, menu, dialog, pictures, video, audio …; roles navigation, banner, complementary, contentinfo, dialog, menu; class or id words such as comment, share, related, promo, advert, newsletter, cookie, sidebar, paywall, sponsored, byline — and short furniture lines ("subscribe", "sign up", "continue reading", "skip to content" …). Keeps headings h1–h6, paragraphs, quotes, list items (numbered in an ordered list), line breaks. Decodes `&amp;`, numeric and the common named entities. Drops a first heading that only repeats the card's title. Fewer than **60 words** = no clean text.
- **Where it is kept**: a folder `Reading/` beside the list — in the app's iCloud container (`Documents/Reading/`), or in Application Support without iCloud. One file per card: `<card id>.json` (`ReadingCopy`: id, url, blocks of kind heading / paragraph / item / quote with text, level and number, fetchedAt). Never inside `watchlater.json`, so a long article does not grow the shared list, and iCloud brings the copy to the other device the way it brings transcripts.
- A copy is not made again once it is there (not refreshed when the page changes) — unless he asks: **Make a new copy** (`wl-reader-recopy`), a text button beside "Open the page" under the title, shown only with a copy and online. It fetches the page again; the old copy is replaced only when the new one works. If it fails, the old copy stays and a message says why.
- A copy made on the other device is fetched from iCloud, never overwritten by a second copy: while it is still downloading, the page says "The copy is coming from iCloud…" (`wl-reader-loading`) for up to 6 s, then makes its own.
- The place and the marks' places travel too: opening the page asks iCloud for a fresh place file and reads it coordinated; the later `savedAt` wins, an older place never covers a newer one. Mark places are also kept in `Reading/<card id>.marks.json` and put back if an older app dropped them. So the reading place follows him between iPhone and Mac.

### When there is no copy (the fallback)
One sentence, the card's summary if it has one, and a full-colour **Open the page** (`wl-reader-open`) that opens the original in the browser (Safari). The sentences (`wl-reader-trouble`):
- offline and no copy yet: "There is no offline copy of this page yet, and no connection to make one."
- nothing back within 15 s: "The page did not load — no connection, or it took longer than 15 seconds."
- no clean text: "This page has no clean text to show — it may be behind a paywall, or built only with scripts."

Without a copy, Keep a thought still works; the thought has no place.

### Where he left off (position saving)
- The place is the share of the text above the top of the screen (0 … 1). When the end of the text is on screen after he has scrolled, it is 1 (read to the end).
- Saved when the page closes, when the app leaves the front (scene phase), and on Done reading — only if he scrolled (opening and closing does not save 0), and only when it moved by more than 0.4 %.
- Kept in `Reading/<card id>.pos.json` (`ReadingPosition`: at, savedAt), its own tiny file, so scrolling never rewrites the list. Read at launch for the progress lines (`Store.readAt`).
- On opening, after 0.25 s the page scrolls to the block that holds that place. A place counts letters, not lines (`ReadingCopy.starts`, `block(at:)`), so a place saved on the iPhone lands on the same words on the Mac, whose lines are much longer.

### Kept thoughts (marks with a place)
- `Mark.at`: where in the text the thought was kept, 0 … 1, optional. Shown as "at 35 %" (`Mark.positionLabel`, rounded) as plain words in a capsule (no page sign — that sign means "article" elsewhere), in the tab's soft colour (`wl-mark-at-<index>`). Tap it: the page scrolls (0.3 s) to the block at that place.
- iPhone: Keep a thought takes the place when the field opens; the one-line field "A quote, or what you think" (`wl-reader-keep-text`), Keep (`wl-reader-keep-save`, or Return), "Kept at N % of the text", Cancel (`wl-reader-keep-cancel`, Escape on a keyboard). Empty: "Write the quote or the thought first." The message says "Kept at 35 %" ("Kept" when there was no copy).
- Mac: "Keep a quote or a thought" takes the place the text is at when the thought is added.
- Order: marks with a time by time; marks without one by place when both have a place, otherwise by when they were written.
- The Obsidian export writes a kept thought as before, without its place.

### Done and undone
- Done reading = Watched for an article: `watchedAt` is set, the card moves to the Library with its thoughts and notes; the message "Read" with Undo.
- In the Library the row's Unread (`wl-untick-<id>`) or Mark as unread on the page clears it; the message says "Unread — back on Read" (videos: "Unwatched — back on Watch"); Undo puts back the original day.

### Old data and the other device
- `Mark.at` is absent in older files: such marks decode as plain thoughts with no place (Core test `ReadingTests`).
- A device still on 0.10 shows articles on its Watch tab and reads lists written by 0.11 (it ignores the new field). If it changes a card, that card's thoughts may lose their place there; the thoughts themselves stay.
- Removing a card leaves its copy and position files in `Reading/` (not cleaned up yet).

### Tests and guide
- Core: `ReadingTests` (extractor, old and new marks). UI test 12 `testReadTabOpensAnArticle`: an article is not on Watch, Read opens, the article opens as clean text with its thought "at …" and Done reading.
- Demo data for test runs only (`-uiTesting -seed`): three invented articles with clean copies ("Why we sleep, in eight minutes" with one thought at 35 %, "The quiet power of a morning walk" read 40 %, "How bread rises" read 75 %) and one page ("A cabin at the edge of the map").
- How it works: a part "Read: articles and pages" with the picture `read` — two parts stacked with a torn edge: the Read list (1 a row, 2 the progress line) and the end of an article (3 the clean text, 4 "at 35 %", 5 Keep a thought, 6 Done reading). Watch, Card, Library, Topics and On the Mac lines updated. `testGuidePictures` takes it (`read` and `read~2`). How it works now has 16 parts (9 with a picture). The Watch picture's card is lifted by a measured slow drag (Watch got shorter); after a re-cut, two circles are set by hand in `guide-marks.json`: card 4 left of the length badge, learn 1 at the summary's left edge. A night shot whose scroll differs from the day shot must be lined up before `tools/guide-pictures.py` (it cuts both with the day's numbers).
- Signs in this app: 20 (was 16) — new: "2 kept", the progress line with "40 % read", "at 35 %" (plain words, no page sign), indigo Read; the tab colours sign lists six.

## Version 0.10 (15 Dec 2026)

### Card corners (marks with one meaning each)
- Top-left: **Pick** — `PickMark`, an empty circle (2 pt stroke) that gets a filled dot when the card is picked; the capsule fills in the tab colour. Picked cards show the picked bar (Watched, Together, Check, Remove, clear). Id `wl-pick-<id>`, accessibility label "Pick", value on/off.
- Top-right: **Pin** — pin mark + word; filled in the tab colour while pinned. Id `wl-pin-<id>`.
- Bottom-left: **Together** — two-heads mark + word; filled in the Together colour (Pair, pink #c2407f / night #f08cbd) while on. Id `wl-pair-<id>`.
- Bottom-right: the length badge (black 75 %), or the amber "How long?" button when the length is unknown (since 0.12 only for things that play; an article shows its copy's "N min", or nothing). A Short (≤ 1 min) shows **SHORT** in a neutral grey badge (`Paper.shortBadge`, white 34 %) just left of the length. Id `wl-short-<id>`.
- Corner words are 15 pt semibold on a 30 pt capsule (card colour at 92 % when off).

### Ticks
- A tick means Watched (or Read) only: the card's Watched/Read button and the picked bar's Watched.
- Library rows carry **Unwatch** / **Unread** (capsule in the Library's soft colour, id `wl-untick-<id>`, accessibility label "Mark as unwatched"/"Mark as unread"); rows keep 84 pt free on the right for it.
- Copy buttons show the word "Copied" for 1.5 s, no tick.

### Colours
- Tabs: Watch green, Library ochre, Topics purple, Find blue, Settings slate (each with accent / soft / ink, day and night).
- Together: pink (Pair / PairSoft), its own colour since 0.10 (was the Topics purple).
- Amber: a card waiting three months (edge, "Three months. Still?" row, Keep), and the How long? button. Note: the amber is the same hue as the Library tab's ochre.
- Danger red: the bin and Remove.

### How it works
- `Guide.parts` (15 parts: 8 with a picture, 7 lines only) in `App/Sources/Guide.swift`; pieces in `App/Sources/GuideKit.swift` (`GuidePartCard`, `GuidePicture`, `GuideNumber`, `GuideLines`, `GuideViewer`, `GuideSignsView`).
- Pictures: `testGuidePictures` (UI test, skipped unless `TEST_RUNNER_GUIDE_SHOTS=<folder>`) walks the seeded list on an iPhone simulator, once light and once dark; `python3 tools/guide-pictures.py <day> <night>` cuts them into `App/Resources/Guide.xcassets` (day + night appearance) and `App/Resources/guide-marks.json` (picture size and circle places in points).
- A tap on a picture (or on "Tap to see it bigger") opens `GuideViewer`: the part full width, pinch / double-tap zoom on the iPhone, 1.5× wide on the Mac, Done (Escape on the Mac).
- Signs in this app: `Guide.signs` (16 entries), drawn with the app's real marks.
- Ids: `guide-course`, `guide-picture-<name>`, `guide-viewer-done`, `guide-sign-<id>`. No ids on containers: on the Mac an id on a container hides its children's.

## How it works in full (the guide's words up to 0.9.3)

Kept here word for word, so no detail is lost now that the guide is short. Where 0.11 changed things (six tabs; articles and pages in Read), the Read later chapter above is what holds.

### What it is for

A list of things you mean to watch or read — YouTube videos, articles, podcasts, any page — sorted by the time you have, not by the date you saved them. Choose 5 min, 20 min or An hour and only what fits is shown. What you have been through moves to the Library, with everything you wrote about it.

### Getting around

Five tabs along the bottom, each with its own colour. Watch (green) is the list of what is waiting. Library (ochre) is what you have watched or read. Topics (purple) gathers things by tag. Find (blue) searches everything. Settings (slate) is your data and this guide. A card you open keeps the colour of the tab you opened it from.

### Library

Tick Watched or Read and a card moves here, keeping its marks and notes. It is grouped into this week, this month and earlier; With notes shows only the cards you wrote something about. The filled tick on the right of each card marks it unwatched (or unread) again: it goes back to Watch, keeping its marks and notes, and Undo puts it back in the Library.

### Topics

Give a card a tag (on its page, or with the tag button on the card) and the tag becomes a topic. A topic shows what is still waiting and what is already in the Library. Cards are linked to each other with Connected on a card's page (since 0.5).

### Find

Type two letters or more. Find looks in titles, channels, tags, your marks, your notes and what was said in the videos, and ignores accents. Each result says where it found the words; a mark or a spoken line shows its time, and tapping the result opens the video at that moment. The pills under the search narrow it down: Everywhere, Waiting or Library, a kind, With notes.

### Saved searches

Save this search keeps what you typed as a chip at the top of Find, on both devices. Tap a chip to run it again. While it is chosen, a small red cross removes it; Undo brings it back.

### What was said

YouTube only gives subtitles to its own player, so the app plays each video once in a tiny, silent, invisible player with subtitles on and keeps the text. It does this by itself, one video at a time, while the app is open — the list does not change. Videos without subtitles are tried again after a week. The text is kept beside your list in iCloud, so the other device has it too. Settings › What was said shows how many videos have it; tap it to look again now.

### Obsidian

Settings › Obsidian vault: choose the vault folder once on each device (the Mac and the iPhone each remember their own). Export to Obsidian writes a folder called WatchLater in it: a note per card — link, channel, dates and tags at the top, then the summary, key points, questions, marks (each a link to that second in the video), your notes and the connected cards — plus a note per topic and an index called WatchLater. Export again whenever you like: only what changed is written, and when nothing changed the folder is not touched at all. Titles with [brackets] show plainly in the note's heading. A note you have changed in Obsidian is left as it is, and the app never deletes anything. Send to Obsidian on a card's page sends just that card.

### Spreadsheet and files

Spreadsheet writes every card as a CSV file that Numbers and Excel open. Back up now writes the whole list as watchlater.json, and Import watchlater.json reads one back — a backup, or the old app's file. Add links from a file adds every link in a text or CSV file, the same as pasting them into Add.

### Look again

Marks you wrote come back in the Library, one at a time, a few a day, starting a day after you wrote them. I remember sends a mark further off each time — three days, a week, three weeks, two months, half a year. Again brings it back tomorrow. Watch it again jumps to that moment in the video.

### Learn

On a video's page, Summarise asks Apple Intelligence — on your device, nothing leaves it — for a short summary, the key points and three or four questions, in the language the video speaks. A long video takes a minute or two: it is read in parts, and the page says which part. It needs the video's subtitles (What was said) and a device with Apple Intelligence switched on; if something is missing, the page says what under the button. The summary is kept on the card, so the other device shows it too. It can get things wrong — the subtitles are there to check. Find more on YouTube searches for the same subject.

### Connected

On a card's page, Link to… connects it with another card; the other card shows the link by itself. Writing [[the other card's title]] in the note links too. → is a link from this card, ← one to it, ↔ both ways. Tap a connected card to open it in the same page; the back button returns. The red cross removes a link you made there, and Undo brings it back. Maybe related suggests cards that share a tag, a channel or title words — Link connects them in one tap. A topic's page lists related topics: the number is how many cards they share.

### A bigger picture

On the Mac a card opens in its own window; drag a corner or use the green button to make it bigger, up to full screen. From about 960 points wide the page goes side by side: the video and your marks on the left, everything else on the right, so the picture is large while you write. YouTube's ⤢ button in the player shows the video alone, full screen; Escape comes back.

### A card's own page

Tap a card's picture or title. A video plays right on the page (a few videos only play on YouTube; then there is a button for that). Under it you can mark moments, write notes and set tags.

### Marks

Write what is worth keeping and press Mark — or the ✓ key on the phone's keyboard. With the video playing and the time box empty, the mark takes the second the video is at; or type a time — 12:34, or 12 for twelve minutes. Tap a mark's time to jump back there. On an article a mark is a quote or a thought. Tap a mark's words to change them; the red bin removes it, and Undo brings it back.

### Notes

Each card has room for a longer note. Write in plain text; # makes a heading and - a list, which is how it will look when it goes to Obsidian later. It saves by itself while you type.

### Articles, podcasts, pages

Share any page to WatchLater, or paste its link into Add. The app reads the page's own title, site, picture and summary. For an article it counts the words and works out the reading time, so it fits the time slots too. Kind pills (Videos, Articles …) appear once you have more than one kind.

### Saving from the phone

In YouTube, tap Share, then More, then WatchLater. The video is on the list before you are back in YouTube — its title and length are filled in the next time this app opens. From Safari or any other app, Share → WatchLater works the same way.

### Saving from the Mac

Press Add. "Take Safari's page" saves whatever Safari is showing (macOS asks once whether WatchLater may talk to Safari). Or paste one link, many links, or a playlist link — a playlist adds every video in it, in order.

### One list on both devices

The list lives in your iCloud Drive, in a folder only this app sees. Each device merges its changes into the file, so nothing one device did is lost because the other was busy. Without iCloud, the list stays on the device.

### Watching and the Library

When you come back to a video you opened, the card asks whether you finished it — one tap answers. Watched (or Read) moves a card into the Library, where it keeps its marks and notes. Mark as unwatched — the filled tick on a Library card, or the button at the bottom of its page — returns it to Watch.

### Pin, Together, Note, Tags

The pin keeps a card at the top. Together marks a video to watch with someone: the Together pill shows them all and copies one link that plays them in order, or a message with the titles. A note is a line in your own words; tags are your own words too, each becoming a filter.

### Plan an evening

Say how many minutes you have and the app picks a set from what is on screen that fills the time as closely as it can. Try another for a different set; Open as one playlist plays them in a row — on the Mac, the phone or the television.

### Shorts

A Short (or anything a minute or less) stays out of the timed slots and out of a planned evening, has its own pill, and is marked SHORT on the card.

### Three months

A video that has waited three months without being kept gets an amber edge and two buttons: Keep, or the bin. The bin can be undone for a few seconds; on the other device the card simply disappears.

### Your data

Settings shows where the list lives, imports the old app's watchlater.json, and writes a backup wherever you choose. Nothing about your list ever leaves your devices and your iCloud.

## 0.11 fix round (review of 21 Dec)
- Settings › Your data shows two named figures instead of one "Waiting": **To watch** (`wl-set-waiting`: count · total time of the open videos and podcasts, with the Watch sign) and **To read** (`wl-set-reading`: count · minutes of the open articles, with the Read sign).
- The kept thought's badge reads "at 35 %" in plain words.
- The Read picture (`read`, `read~2`) and the Settings picture were taken again for these; circles 4 and 5 sit on the badge and Keep as before. "Make a new copy" is above the cut of the picture, so it has a line, not a number.
