# AMS WatchLater — specification

This file is the app's written description. How it works inside the app is short (pictures + one-sentence lines); every detail lives here.

## Version 0.10 (15 Dec 2026)

### Card corners (marks with one meaning each)
- Top-left: **Pick** — `PickMark`, an empty circle (2 pt stroke) that gets a filled dot when the card is picked; the capsule fills in the tab colour. Picked cards show the picked bar (Watched, Together, Check, Remove, clear). Id `wl-pick-<id>`, accessibility label "Pick", value on/off.
- Top-right: **Pin** — pin mark + word; filled in the tab colour while pinned. Id `wl-pin-<id>`.
- Bottom-left: **Together** — two-heads mark + word; filled in the Together colour (Pair, pink #c2407f / night #f08cbd) while on. Id `wl-pair-<id>`.
- Bottom-right: the length badge (black 75 %), or the amber "How long?" button when the length is unknown. A Short (≤ 1 min) shows **SHORT** in a neutral grey badge (`Paper.shortBadge`, white 34 %) just left of the length. Id `wl-short-<id>`.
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

Kept here word for word, so no detail is lost now that the guide is short.

### What it is for

A list of things you mean to watch or read — YouTube videos, articles, podcasts, any page — sorted by the time you have, not by the date you saved them. Choose 5 min, 20 min or An hour and only what fits is shown. What you have been through moves to the Library, with everything you wrote about it.

### Getting around

Five tabs along the bottom, each with its own colour. Watch (green) is the list of what is waiting. Library (ochre) is what you have watched or read. Topics (purple) gathers things by tag. Find (blue) searches everything. Settings (slate) is your data and this guide. A card you open keeps the colour of the tab you opened it from.

### Library

Tick Watched or Read and a card moves here, keeping its marks and notes. It is grouped into this week, this month and earlier; With notes shows only the cards you wrote something about. The filled tick on the right of each card marks it unwatched (or unread) again: it goes back to Watch, keeping its marks and notes, and Undo puts it back in the Library.

### Topics

Give a card a tag (on its page, or with the tag button on the card) and the tag becomes a topic. A topic shows what is still waiting and what is already in the Library. Linking notes to each other comes in a later version.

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
