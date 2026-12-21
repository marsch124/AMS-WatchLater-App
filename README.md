# AMS WatchLater (native)

A list of YouTube videos to watch, sorted by the time you have — on the Mac and
on the iPhone, one list through iCloud. The native successor of the web app in
`AMS WatchLater` (Node engine + Safari page), which it replaces: no engine, no
port, no login item, no drop folder, no shortcut.

## Layout

- `Core/` — Swift package `WatchLaterCore`: the model (videos, the file and its
  merge, YouTube link/page parsing, time slots, the evening planner, Together).
  `cd Core && swift test` runs its tests in seconds.
- `App/Sources/` — the SwiftUI app, one target for iPhone and Mac.
- `App/Share/` — the iPhone share extension (Share → WatchLater).
- `UITests/` — XCUITest, found by accessibility identifier only (`wl-…`).
- `project.yml` — XcodeGen spec; `xcodegen generate` makes the `.xcodeproj`.
- `tools/build.sh [build|test] [iphone|mac] [icloud]` — local builds outside
  `~/Documents` (codesign refuses xattrs there).
- `.github/workflows/tests.yml` — every push: model tests, UI tests on iPhone
  and Mac. `testflight.yml` — by hand: tests, then archive + upload for both
  platforms, released to the *Martin* group. See `TESTFLIGHT.md`.

## Watched and unwatched

A card is watched when `watchedAt` is set; it then lives in the Library tab.
Unwatching clears `watchedAt` (marks, notes, tags stay) and the card is back on
Watch. Three ways: the filled tick on each Library row (`UntickButton`,
`wl-untick-<id>`), "Mark as unwatched" on the card (`wl-untick-<id>`) and at the
foot of the card's page (`wl-item-undone`). The toast's Undo restores the
original `watchedAt`. UI test 10 covers it.

Since 0.11 an article or page waits on **Read** instead of Watch, and Unread sends it
back there ("Unread — back on Read").

## Data

`watchlater.json` — the web app's format plus `modifiedAt` per card. Lives in
the app's iCloud container (`Documents/`), or Application Support without
iCloud. Every write merges against the file first (`LibraryFile`); a removal is
a tombstone kept 30 days so the other device hears about it. A dated safety
copy is written once a day beside the file and never replaced by a smaller one.
Thumbnails are per-device, in Caches.

## Obsidian export

Settings › Obsidian vault picks a folder once per device (security-scoped
bookmark on the Mac). Export writes `<vault>/WatchLater/`: one note per card
(`ObsidianExport.note`: YAML front matter with the title as written, then a
`# heading`, link, topic links, note, summary, key points, questions, marks as
timed YouTube links, his notes with `[[Title]]` re-pointed to file names, and
Connected), one note per topic in `Topics/`, and the index `WatchLater.md`.
File names drop `/ \ : * ? " < > | # ^ [ ]`; macOS stores them decomposed (NFD)
while links are written composed (NFC) — Obsidian resolves both (checked
4 Nov 2026 with Swedish titles). Headings escape `[` and `]` (0.9.1) so a title
with brackets does not look like a link.

`.watchlater-export.json` holds a fingerprint of each note as last written.
`plan()`: same text → leave; on disk equals the last written → update; anything
else (his edit, or a note not written by the app) → keep his. Nothing is ever
deleted. The manifest is saved only when it changed (0.9.1), so an export with
nothing new leaves the folder untouched; the report line carries the
accessibility value "vault still" / "vault touched" (UI test 8).

## Doors for a link

- iPhone: the share extension writes straight into the iCloud file (bare card;
  the app fills title/length next time it looks) or, without iCloud, into the
  app group inbox.
- Mac: Add sheet (paste, or "Take Safari's page" via Apple events), and the
  URL scheme `amswatchlater://add?url=…`.
- Mac, one keystroke: `~/Applications/Add to WatchLater.app` (Raycast), built by
  `tools/launcher/build.sh` from `add-to-watchlater.applescript` — reads Safari's
  (or Chrome's) front page and opens `amswatchlater://add?url=…` in the background.

The old web app (Node engine on :7821, Dock/Raycast applets, iCloud drop folder)
was retired on 2026-09-28: folder `Legacy/AMS WatchLater (web app)`, GitHub repo
`AMS-WatchLater` archived. Nothing was left in it that this app does not have.

## Version 0.9.3 (8 Dec 2026): the course line
The first line of Settings > How it works, "Course: learn it with a practice screen" (`guide-course`), opens https://claude.ai/artifact/P5Mv3cJ29Rzfr8tDxLEWzD in the browser.

## Version 0.9.2 (1 Dec 2026): the Mac file name
The Mac app's file is named "AMS WatchLater.app" (PRODUCT_NAME, with a space). Module and executable keep the name AMSWatchLater; bundle ids, the iCloud list, settings and the iPhone name are unchanged. What's new has a 0.9.2 entry.

## Version 0.12 (21 Dec 2026): copies at save time, short reads, quotes
The clean copy of an article is made in the background soon after it is saved (one at a
time; a failed page is tried again after an hour, a page without clean text after a day).
Each Read row shows its reading time ("6 min", words ÷ 220, rounded up) once the copy is
there, with All / 5 min or less filters. Hold a paragraph (right-click on the Mac) and choose
"Keep as a thought" to keep it as a quoted thought at its place.
Every detail: `docs/spec.md`, chapter "Version 0.12".

## Version 0.11 (21 Dec 2026): Read later
A sixth tab, Read (indigo), for articles and pages: a clean reading copy kept offline in
`Reading/` beside the list, the place he left off, thoughts kept "at 35 %", Done reading.
Every detail: `docs/spec.md`, chapter "Version 0.11 — Read later".
