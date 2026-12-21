import SwiftUI

/// The app's own story: what changed, and how it works. One list, read by the
/// version pill and by the guide, so they can never disagree.
struct Release: Identifiable {
    var id: String { version }
    let version: String
    let date: String
    let headline: String
    let lines: [String]
}

enum Guide {

    /// The version the app shows itself — set in project.yml, read from the
    /// bundle, so TestFlight and the pill always agree.
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    /// Newest first. Every release adds an entry — never edits an old one.
    static let releases: [Release] = [
        Release(version: "0.12", date: "2026-12-21",
                headline: "Clean copies by themselves, short reads, and quotes",
                lines: [
                    "New: the clean copy of an article is now made by itself soon after you save it — from Add, from the share sheet, or on your other device. Before, it was made only the first time you opened the article.",
                    "The copies are made one at a time, quietly in the background, while the app is open. When you leave the app they stop; a copy that is almost done is still saved.",
                    "The device you saved on makes the copy straight away. Your other device waits 10 minutes, so the copy usually comes through iCloud instead of being made twice; a new phone first waits until iCloud has listed the copies already made.",
                    "Right after the app starts it waits 2 minutes before making copies, so copies your other device already made can arrive first — also for articles saved before this update. An article you save on this device right then is copied at once.",
                    "Copies made by themselves use Wi-Fi only — never mobile data, and not in Low Data Mode. Opening an article still makes its copy on any connection.",
                    "Without a connection nothing is tried and nothing counts as failed; the copies start when you are back online.",
                    "A page that did not answer is tried again at most once an hour. A page with no clean text (the one that says “Open the page”) is tried at most once a day.",
                    "If two devices still make a copy of the same article at once, the fuller one is kept (or the newer, when they are as long) and the other is removed.",
                    "If you open an article while its copy is being made, the page simply waits for that same copy — it is never made twice. A copy that is there is never replaced, except by Make a new copy.",
                    "New: each row in Read shows how long the article takes to read, like “6 min”, once its clean copy is there. Without a copy the row shows no time at all — never “0 min”.",
                    "Changed: the reading time now comes from the clean copy itself, at 220 words a minute, rounded up, at least 1 minute. Before, it was the page's own guess taken when you saved it (for example “11 min read”), at 230 words a minute.",
                    "Changed: an article shows this one time everywhere — its row in Read, its reading page, its card in the Library and Find (“6 min”, before “11 min read”), and Settings › To read. Videos and podcasts keep their own length.",
                    "Changed: the minutes beside Read's heading and beside Settings › To read add up only the articles that have a clean copy, and show once every article has its copy (a page with no clean text does not count); until then they show only how many articles wait. Before, they added up the pages' guesses.",
                    "An article in the Library without a copy no longer shows “How long?”; that question is now only for videos and podcasts.",
                    "New: two buttons under Read's heading, All and 5 min or less. 5 min or less shows only the articles whose copy takes five minutes or less.",
                    "When 5 min or less has nothing, one sentence says why: “No short reads yet — copies are still being made”, “Copies are made when you are online”, “Some copies are still coming from iCloud”, “Copies are made on Wi-Fi”, or “No reads of 5 minutes or less”.",
                    "New: press and hold a paragraph while reading (right-click on the Mac) and choose Keep as a thought. The paragraph lands in the thought box in “curly quotes”, ready to trim or to add your own words. A line by Keep a thought says so: “Or hold a paragraph to quote it” (Mac: “Or right-click a paragraph to quote it”).",
                    "If you were already writing a thought, the quote is added under your words on a new line; your words are never replaced.",
                    "On the Mac, right-clicking a paragraph also offers Copy paragraph. The text there can no longer be selected with the mouse, so the right-click always shows these two choices.",
                    "The quoted thought is kept where that paragraph starts, shown as “at 15 %”, and Keep saves it like any thought. Cancel keeps nothing, just like Cancel on Keep a thought.",
                    "A very long paragraph is cut at about 600 letters, at the end of a word, and ends with “…”.",
                    "The quote is kept in the thought's own words, so a device still on 0.10 or 0.11 shows it too.",
                    "An article's thought box now grows with what you write (up to 3 lines, 8 or 10 while quoting), and Return starts a new line. Keep saves it; on the Mac ⌘Return keeps it too while you type in the box, and then the Keep button shows ⌘↩. On the Mac the box is 3 lines tall, 8 with a quote. Before, it was one line and Return saved. A video's Mark a moment box stays one line, where Return marks.",
                    "On the Mac the thought box always has a Cancel, and Escape cancels while you type in it; while quoting it also says where the paragraph starts.",
                    "If Undo after Make a new copy cannot put the old copy back, a message says “Undo did not work — the new copy stays”.",
                    "How it works: the Read part has a new picture (day and night) with the two buttons and “6 min”, and new lines on copies made by themselves and on Keep as a thought.",
                    "Signs in this app: one new sign, “6 min” — the reading time of the clean copy. 21 signs in all; before, 20.",
                ]),
        Release(version: "0.11", date: "2026-12-21",
                headline: "Read later: a tab of its own for articles",
                lines: [
                    "New tab: Read, in indigo, for articles and web pages. It sits next to Watch, so the app now has six tabs: Watch, Read, Library, Topics, Find and Settings. Before, there were five.",
                    "Your articles and pages moved from Watch to Read by themselves; their marks, notes and tags came along. Watch now holds only videos and podcasts, so 5 min, 20 min, An hour and Plan an evening pick only things to watch or listen to.",
                    "Each row in Read shows the picture, the title, the site and how many minutes it takes to read. Once you have started, a thin line and “40 % read” show how far you are; “Read to the end” once you have finished.",
                    "The Read tab carries a small number: how many articles are waiting, the same as the number on Watch.",
                    "Tap an article and it opens as a clean reading page: only the words, headings, lists and quotes, in comfortable lines — no adverts, menus or pop-ups.",
                    "The first time, the app makes this clean copy from the page (it says “Making a clean copy of the page…”). After that the copy is kept, so the article opens without internet — on the other device too.",
                    "The page remembers where you stopped. Close it, switch to another app or put the phone away, and next time it opens at the same spot — on the iPhone and on the Mac.",
                    "Keep a thought: at the bottom of the page, write a quote or what you think and press Keep. It remembers where in the text you were, shown as “at 35 %” (just those words). Tap “at 35 %” later and the page scrolls back to that spot.",
                    "The thoughts you kept are listed under the text, in the order they come in the article. Rows in Read and in the Library say how many: “2 kept” (videos still say “2 marks”).",
                    "Done reading — the full-colour button at the bottom of the page — moves the article to the Library with everything you kept.",
                    "In the Library, Unread now sends an article back to Read; before, it went to Watch. The message says “Unread — back on Read”, and Undo puts it back in the Library.",
                    "When there is no clean copy — no internet, a page behind a paywall, or a page that took more than 15 seconds — the page says why in one sentence and offers “Open the page”, which opens it in Safari. A clean copy has “Open the page” under its title too, for the original.",
                    "Read has its own Add button. A link added there lands where it belongs: an article in Read, a video in Watch.",
                    "Press and hold a row in Read (right-click on the Mac) for Done reading or Remove.",
                    "On the Mac, a wide window shows the text on the left, never wider than a comfortable line, with Done reading, Keep a quote or a thought, your notes and tags in a column on the right.",
                    "How it works: a new part, Read, with a picture (day and night); Watch now says six tabs and that articles are in Read; Library says Unread sends an article back to Read; Topics says how cards are linked (Connected).",
                    "Signs in this app: four new signs — the indigo colour of Read, the reading line with “% read”, “at 35 %” on a kept thought, and “2 kept”. 20 signs in all; before, 16.",
                    "Make a new copy: under the title of an article there is now “Make a new copy” (next to “Open the page”). Use it when the first copy was only a teaser or a cookie page. If the new copy fails, the old one stays and a message says why.",
                    "On a second device the copy is not made again: while it comes from iCloud, the page says “The copy is coming from iCloud…” for a few seconds.",
                    "Where you stopped, and where you kept a thought, now follow you between iPhone and Mac, and opening and closing a page no longer moves the place. Articles on pages with oddly named parts, Swedish letters and very long pages are read properly too.",
                    "Settings › Your data now shows two lines, To watch and To read, each with its tab's sign and its own count and time. Before, one line “Waiting” mixed videos and articles.",
                    "Fixed: an old guide text still said linking cards to each other would come in a later version. It has been here since 0.5 (Connected), and How it works now says so under Topics.",
                ]),
        Release(version: "0.10", date: "2026-12-15",
                headline: "Clearer marks, and How it works with pictures",
                lines: [
                    "Pick a card: the round button in the picture's top-left corner is now an empty circle that fills when you pick the card, with the word Pick beside it. Before, it was a tick — the same mark as Watched.",
                    "The three corner buttons on a card's picture now carry their words: Pick, Pin and Together. Before, they were three round icons with no words.",
                    "A tick now means one thing only: Watched (or Read). In the Library, the filled tick on each row is now a small button that says Unwatch (Unread for an article); it does the same as before — sends the card back to Watch with its marks and notes. Copying a link no longer shows a tick, only the word Copied.",
                    "SHORT now has a grey badge of its own, beside the length in the picture's bottom-right corner. Before, it was purple, the same colour as Together, and sat in the top-left corner.",
                    "Together has its own colour now, pink, on the corner button, the Together pill and the Together bar. Before, it was the same purple as the Topics tab.",
                    "How it works is rebuilt: 8 parts with a picture of the real screen (day and night, invented examples) and 7 parts of short lines — 15 parts in all, each line one sentence. Before, it was 26 parts of paragraphs. Numbered circles on a picture match the numbered lines; tap a picture to see it bigger.",
                    "New in How it works: Signs in this app — 16 marks and colours, each with what it means.",
                    "Every detail the old paragraphs held is kept in the app's written description (docs/spec.md).",
                    "Behind the scenes: the step that hands a new build to your TestFlight group was refused by Apple last time (0.9.3 never reached you); it now uses the way Apple accepts, and each build now carries a What to Test note.",
                ]),
        Release(version: "0.9.3", date: "2026-12-08",
                headline: "A line that opens the course",
                lines: [
                    "How it works now starts with a line, “Course: learn it with a practice screen”, that opens this app's course in the browser. Before, the guide began with its first part. Now you tap the first line and a practice screen opens where you try every part without touching your own list.",
                    "Nothing else changes: your list, your notes and your settings stay the same.",
                ]),
        Release(version: "0.9.2", date: "2026-12-01",
                headline: "A tidier name on the Mac",
                lines: [
                    "On the Mac, the app's file is now called “AMS WatchLater” with a space, like your other apps, so Finder, Alfred and Spotlight show it that way. Before, it was “AMSWatchLater”, all joined.",
                    "Nothing else changes: your list, your notes, your settings and the name on the iPhone stay the same.",
                ]),
        Release(version: "0.9.1", date: "2026-11-04",
                headline: "Tidier notes in Obsidian",
                lines: [
                    "A title with square brackets — like \"OpenAI:s AI-agenter hackade sig ut [Hugging Face-incidenten förklarad]\" — used to show in the note's heading in Obsidian as if part of it were a link. The heading now shows the brackets as plain text. The title at the top of the note keeps them as they are.",
                    "The next time you export, the notes whose heading had brackets are updated once. A note you have changed in Obsidian is still left as it is.",
                    "Exporting again when nothing has changed now leaves the WatchLater folder in your vault completely still. Before, it rewrote a small bookkeeping file every time, so iCloud synced for nothing.",
                    "Checked on the Mac on 4 Nov: choosing the vault, exporting 43 notes, quitting and reopening (the vault was remembered), exporting again (\"Nothing new to write\"), and links to Swedish titles with å, ä and ö opening in Obsidian.",
                ]),
        Release(version: "0.9", date: "2026-11-02",
                headline: "Mark as unwatched",
                lines: [
                    "In the Library every card now has a filled tick on its right. Tap it and the card is unwatched (or unread) again: it leaves the Library and waits on Watch, with its marks and notes kept.",
                    "A short message says \"Unwatched — back on Watch\" with Undo; Undo puts the card back in the Library with the day you first watched it, not today.",
                    "The button that used to say \"Back to the list\" — on a card and at the bottom of a card's page — now says \"Mark as unwatched\" (\"Mark as unread\" for an article or page).",
                    "Ticking a card Watched now says \"Watched\" or \"Read\", whichever it is.",
                ]),
        Release(version: "0.8", date: "2026-11-02",
                headline: "A bigger picture on the Mac",
                lines: [
                    "On the Mac a card now opens in its own window. Make it as big as you like — drag a corner, or the green button for full screen.",
                    "When the window is wide, the page goes side by side: the video large on the left with Mark a moment and your marks under it, and the title, What was said, Learn, Notes, Connected and Tags in a column on the right. You can watch big and write at the same time.",
                    "YouTube's own full-screen button (the ⤢ in the player) now works, for when you only want to watch.",
                    "On the iPhone, and in a narrow window, the page stays one column as before.",
                ]),
        Release(version: "0.7", date: "2026-09-28",
                headline: "Your knowledge in Obsidian",
                lines: [
                    "Settings › Obsidian and other apps: choose your vault once, then Export to Obsidian writes a folder called WatchLater into it — one note per card with its link, dates, tags, summary, key points, marks and notes, one note per topic, and an index.",
                    "Marks become times you can click: they open YouTube at that second. Connected cards and topics become [[links]], so Obsidian's graph and backlinks work.",
                    "A note you change in Obsidian is never replaced by a later export, and nothing is ever deleted.",
                    "Send to Obsidian on a card's page sends just that card.",
                    "Spreadsheet writes everything as a CSV file for Numbers or Excel. Add links from a file adds every link in a text or CSV file.",
                ]),
        Release(version: "0.6", date: "2026-09-28",
                headline: "Learn more from what you saved",
                lines: [
                    "Look again: your old marks come back in the Library, a few a day. I remember sends a mark further off each time — three days, a week, three weeks, two months; Again brings it back tomorrow.",
                    "A video's page has a new part, Learn. Summarise makes a short summary, the key points and questions to check yourself — by Apple Intelligence, on your device, from what was said. The questions hide their answers until you tap.",
                    "A summary is kept on the card, so your other device shows it even if it cannot make one itself.",
                    "Find more on YouTube, on a card and on a topic, searches for more on the same thing.",
                ]),
        Release(version: "0.5", date: "2026-09-28",
                headline: "Connect what you saved",
                lines: [
                    "A card's page has a new part, Connected. Link to… picks another card and links the two. The other card shows the link too — you only make it once.",
                    "Writing [[a card's title]] in a note links as well, the way Obsidian does it, so the links survive the export to Obsidian later.",
                    "Tap a connected card and it opens right there, with a back button to where you came from. You can walk from card to card.",
                    "Maybe related suggests up to three cards that share a tag, a channel or words in the title. One tap on Link connects them.",
                    "A topic's page shows its related topics — the ones that share cards with it.",
                    "The message with Undo (after removing a mark or a link) now shows on a card's page too; before, it was hidden behind it.",
                ]),
        Release(version: "0.4", date: "2026-09-28",
                headline: "Find what was said in a video",
                lines: [
                    "Find now searches what was said in your videos too — not only titles and notes. A result shows the words and the moment they were said, and opens the video right there.",
                    "The app collects the subtitles of each video quietly by itself, a few seconds per video, while it is open. Settings › What was said shows how many it has.",
                    "On a video's own page, What was said lists the whole transcript with a search of its own. Tap a line's time to jump there; Keep turns the line into a mark.",
                    "Save a search you use often: it becomes a chip at the top of Find, on both devices. Tap it to run it again; while it is chosen, the red cross removes it.",
                    "Filters narrow a search down: Everywhere, Waiting or Library, a kind (Videos, Articles …) and With notes.",
                ]),
        Release(version: "0.3", date: "2026-09-28",
                headline: "Five tabs, each in its own colour",
                lines: [
                    "The app has a tab bar now, the way AMS Instructions does: Watch, Library, Topics, Find and Settings.",
                    "Every tab has its own colour — green, ochre, purple, blue, slate — and everything on it wears that colour: the heading, the section titles, the buttons and pills, even the page of a card you open from there. You can always tell where you are.",
                    "Watch is the list, by the time you have. Library is what you have watched or read, grouped by when, with your marks and notes.",
                    "Topics collects things by subject: every tag you give a card becomes a topic, showing what is still waiting and what is already in the Library.",
                    "Find searches everything at once — titles, channels, tags, your marks and your notes, in the list and the Library — and shows where it found the words, with a mark's time.",
                    "Settings holds your data, import and backup, how to save from the phone, How it works and What's new.",
                ]),
        Release(version: "0.2", date: "2026-09-28",
                headline: "Notes while watching — and anything with a link",
                lines: [
                    "Tap a card's picture or title and it opens its own page. Videos play right there, so you can write while you watch.",
                    "Mark a moment: write what is worth keeping and press Mark — it remembers the second the video is at. Tap the time later and the video jumps back to it. (Or type a time yourself: 12:34, or just 12 for twelve minutes.)",
                    "Every card has a Notes page of its own for anything longer — what it taught you, what to try. It saves as you type.",
                    "Articles, podcasts and web pages can now be saved too, from the share sheet or Add. The app reads their title, site, picture and summary, and works out how long an article takes to read, so it fits the 5 / 20 / 60 minute slots like a video does.",
                    "Watched becomes the Library: what you have watched or read moves there with its marks and notes, instead of disappearing.",
                    "Search now also looks inside your notes and your marks.",
                ]),
        Release(version: "0.1", date: "2026-09-27",
                headline: "The list, now native — on the Mac and on the phone",
                lines: [
                    "The same list on both devices, through iCloud. Save a video on the phone and it is on the Mac when you sit down; tick it off on the Mac and the phone knows.",
                    "On the phone, saving is Share → WatchLater, straight from YouTube (tap More first — YouTube's own share panel hides the share sheet). No shortcut, no folder.",
                    "On the Mac, one button asks Safari for the page you are looking at. Pasting a window of links still works, and so does a whole playlist.",
                    "Everything the web app did is here: I have 5 min / 20 min / an hour, notes, tags, pin, Together and its one-link playlist, Plan an evening, Shorts kept apart, the three-month nudge, and Undo on tick and bin.",
                    "Your data: Import brings the old app's watchlater.json in; Back up now writes a copy wherever you choose.",
                ]),
    ]

    /// Settings › Save from the phone. Every word checked against the real
    /// share sheet — YouTube's own panel hides the system one behind More.
    static let shareSteps: [String] = [
        "In YouTube, tap Share under the video.",
        "YouTube shows its own row of apps first. Scroll it to the end and tap More.",
        "Tap WatchLater. The video is on your list — on the Mac too — before you are back in YouTube.",
        "The first time, WatchLater may be missing from the row: tap More at the end of the app row, switch WatchLater on, and it stays.",
        "Safari and other apps: Share, then WatchLater. Articles and any page work the same way — they wait in Read.",
    ]

    // MARK: How it works (0.10: pictures + short lines; every detail of the old
    // paragraphs is in docs/spec.md, "How it works in full"; 0.11 adds Read)

    private static func N(_ n: Int, _ t: String) -> GuideLine { GuideLine(n: n, text: t) }
    private static func L(_ t: String) -> GuideLine { GuideLine(n: nil, text: t) }

    static let parts: [GuidePart] = [
        GuidePart(tab: .watch, title: "Watch: your list", picture: "watch", lines: [
            N(1, "5 min, 20 min, An hour: show only what fits the time you have."),
            N(2, "Plan an evening picks a set that fills the minutes you give it."),
            N(3, "Each card is one video or podcast; tap its picture or title to open it."),
            L("The green Add button at the bottom saves a link — pasted, shared, or Safari's page on the Mac."),
            L("Articles and pages wait in Read, the indigo tab next to Watch."),
            L("Six tabs along the bottom, each in its own colour: Watch, Read, Library, Topics, Find, Settings."),
        ]),
        GuidePart(tab: .watch, title: "A card", picture: "card", lines: [
            N(1, "Pick: the circle fills; picked cards get one bar to mark them Watched, Together or Remove at once."),
            N(2, "Pin keeps the card at the top of the list."),
            N(3, "Together: to watch with someone; the Together pill copies one link that plays them all."),
            N(4, "The length; SHORT in grey beside it means a minute or less, kept out of the time slots."),
            N(5, "Your own line about it; tap to write or change it."),
            N(6, "Watched moves the card to the Library."),
            N(7, "The tag button gives it tags; each tag becomes a topic."),
            N(8, "The red bin removes it; Undo brings it back for a few seconds."),
        ]),
        GuidePart(tab: .watch, title: "A card's own page", picture: "page", lines: [
            N(1, "The video plays right on the page, so you can write while you watch."),
            N(2, "Mark a moment: write what is worth keeping and press Mark — it takes the second the video is at."),
            N(3, "Tap a mark's time to jump back there; tap its words to change them."),
            L("Further down: Notes for anything longer, Tags, What was said, Learn and Connected."),
        ]),
        GuidePart(tab: .read, title: "Read: articles and pages", picture: "read", lines: [
            N(1, "All shows every article; 5 min or less only the short ones."),
            N(2, "Each row says how long it takes, “6 min”, once its clean copy is made; tap to open."),
            N(3, "The thin line and “40 % read” show how far you are; “1 kept” counts your thoughts."),
            N(4, "It opens as clean text, kept on your devices, so it reads without internet."),
            N(5, "A thought shows where you kept it, “at 35 %”; tap that to go back to the spot."),
            N(6, "Keep a thought: write, then Keep (⌘↩ on the Mac); Return is a new line. It keeps your place."),
            N(7, "Done reading moves the article to the Library."),
            L("The clean copy is made by itself after you save, one at a time, on Wi-Fi, while the app is open."),
            L("The minutes beside Read count only articles with a clean copy, once all of them have one."),
            L("Hold a paragraph (right-click on the Mac) and choose Keep as a thought to quote it."),
            L("The page opens where you stopped, on the iPhone and on the Mac."),
            L("No clean copy? One sentence says why, and Open the page opens it in Safari."),
            L("Under the title, Make a new copy fetches the page again; if it fails, the old copy stays."),
        ]),
        GuidePart(tab: .library, title: "Learn", picture: "learn", lines: [
            N(1, "Summarise makes a short summary, key points and questions — on your device, from what was said."),
            N(2, "The questions hide their answers until you tap them."),
            L("It needs the video's subtitles and Apple Intelligence; if one is missing, the page says which."),
            L("Find more on YouTube searches for more on the same subject."),
        ]),
        GuidePart(tab: .library, title: "Library", picture: "library", lines: [
            N(1, "Look again brings back a few of your old marks each day."),
            N(2, "Everything you have watched or read, grouped by when, with its marks and notes."),
            N(3, "Unwatch sends a video back to Watch, Unread an article back to Read; marks and notes stay."),
            L("With notes shows only the cards you wrote something about."),
        ]),
        GuidePart(tab: .topics, title: "Topics", picture: "topics", lines: [
            N(1, "Every tag is a topic: tap it to see what is waiting and what is in the Library."),
            L("A topic's page lists related topics — the ones that share cards with it."),
            L("To link one card to another, use Connected on a card's page."),
        ]),
        GuidePart(tab: .find, title: "Find", picture: "find", lines: [
            N(1, "Type two letters or more: titles, channels, tags, your marks, your notes and what was said."),
            N(2, "The pills narrow it down: Everywhere, Waiting or Library, a kind, With notes."),
            N(3, "A result says where it found the words; a spoken line opens the video at that second."),
            L("Save this search keeps it as a chip at the top, on both devices."),
        ]),
        GuidePart(tab: .settings, title: "Settings", picture: "settings", lines: [
            N(1, "Your data: where the list lives, To watch and To read, Import, and Back up now."),
            N(2, "Obsidian and other apps: choose your vault once, then Export to Obsidian."),
            L("About, at the bottom: this guide, and What's new with the version."),
        ]),
        GuidePart(tab: .watch, title: "Saving from the phone and the Mac", lines: [
            L("Phone: in YouTube tap Share, then More, then WatchLater."),
            L("Safari or any other app: Share, then WatchLater."),
            L("Mac: Add, then Take Safari's page — or paste one link, many links or a playlist."),
        ]),
        GuidePart(tab: .watch, title: "Connected", lines: [
            L("On a card's page, Link to… connects it with another card; both show the link."),
            L("Writing [[another card's title]] in a note links too."),
            L("→ is a link from this card, ← one to it, ↔ both ways."),
            L("Maybe related suggests cards that share a tag, a channel or title words."),
        ]),
        GuidePart(tab: .watch, title: "What was said", lines: [
            L("The app collects each video's subtitles by itself, one at a time, while it is open."),
            L("Settings › What was said shows how many videos have them."),
            L("On a card's page, tap a line's time to jump there; Keep turns it into a mark."),
        ]),
        GuidePart(tab: .watch, title: "Three months", lines: [
            L("A card that waited three months gets an amber edge and asks: Keep, or the bin."),
        ]),
        GuidePart(tab: .settings, title: "Obsidian, spreadsheet and files", lines: [
            L("Export to Obsidian writes a note per card, a note per topic and an index."),
            L("Export again any time: only what changed is written, and a note you changed is left alone."),
            L("Spreadsheet writes a CSV file for Numbers or Excel."),
            L("Add links from a file adds every link in a text or CSV file."),
        ]),
        GuidePart(tab: .settings, title: "On the Mac", lines: [
            L("A card opens in its own window; make it big and the page goes side by side."),
            L("A wide article shows the text on the left and your thoughts and notes on the right."),
            L("YouTube's ⤢ button shows the video full screen; Escape comes back."),
        ]),
        GuidePart(tab: .settings, title: "One list on both devices", lines: [
            L("The list lives in your iCloud Drive, in a folder only this app sees."),
            L("Both devices merge their changes, so nothing is lost."),
            L("Nothing about your list leaves your devices and your iCloud."),
        ]),
    ]

    // MARK: Signs in this app (0.10; 0.11 adds Read) — one meaning per mark and colour.

    static let signs: [GuideSign] = [
        GuideSign(id: "pick", meaning: "Pick this card for a bulk action; the circle fills when picked.",
                  mark: AnyView(SignCapsule(word: "Pick", on: false) { PickMark(size: 15) })),
        GuideSign(id: "pin", meaning: "Pinned: stays at the top of the list.",
                  mark: AnyView(SignCapsule(word: "Pin", on: true, tint: TabTheme.watch.accent) { PinMark(size: 15, filled: true) })),
        GuideSign(id: "together", meaning: "Together: to watch with someone. This colour means Together only.",
                  mark: AnyView(SignCapsule(word: "Together", on: true, tint: Paper.pair) { PairMark(size: 15, filled: true) })),
        GuideSign(id: "tick", meaning: "Watched (or Read). A tick means nothing else.",
                  mark: AnyView(HStack(spacing: 4) { TickMark(size: 15); Text("Watched").font(.system(size: 15, weight: .medium)) }
                    .foregroundStyle(TabTheme.watch.ink))),
        GuideSign(id: "unwatch", meaning: "Unwatch: back to Watch, keeping marks and notes.",
                  mark: AnyView(Text("Unwatch").font(.system(size: 15, weight: .semibold)).foregroundStyle(TabTheme.library.ink)
                    .padding(.horizontal, 10).frame(height: 30).background(Capsule().fill(TabTheme.library.soft)))),
        GuideSign(id: "length", meaning: "How long it takes.",
                  mark: AnyView(SignBadge(text: "15:00", fill: Color.black.opacity(0.75)))),
        GuideSign(id: "short", meaning: "A minute or less; kept out of the time slots.",
                  mark: AnyView(SignBadge(text: "SHORT", fill: Paper.shortBadge))),
        GuideSign(id: "howlong", meaning: "A video's or podcast's length is not known yet: tap to type it.",
                  mark: AnyView(SignBadge(text: "How long?", fill: Paper.amber))),
        GuideSign(id: "amber", meaning: "Amber edge: waited three months — Keep or remove it.",
                  mark: AnyView(RoundedRectangle(cornerRadius: 8).strokeBorder(Paper.amber, lineWidth: 2).frame(width: 44, height: 28))),
        GuideSign(id: "bin", meaning: "Remove; Undo brings it back for a few seconds.",
                  mark: AnyView(BinMark(size: 16).foregroundStyle(Paper.danger))),
        GuideSign(id: "pencil", meaning: "What you added: marks and notes.",
                  mark: AnyView(PencilMark().foregroundStyle(TabTheme.watch.accent))),
        GuideSign(id: "tag", meaning: "Tags; each tag is also a topic.",
                  mark: AnyView(TagMark().foregroundStyle(TabTheme.watch.ink))),
        GuideSign(id: "links", meaning: "→ a link from this card, ← one to it, ↔ both ways.",
                  mark: AnyView(Text("→  ←  ↔").font(.system(size: 17, weight: .semibold)).foregroundStyle(Paper.ink))),
        GuideSign(id: "cross", meaning: "Close, clear, or remove a link you made.",
                  mark: AnyView(CrossMark(size: 15).foregroundStyle(Paper.ink))),
        GuideSign(id: "kept", meaning: "How many thoughts you kept from an article; a video says marks.",
                  mark: AnyView(HStack(spacing: 6) {
                      PencilMark().foregroundStyle(TabTheme.read.accent)
                      Text("2 kept").font(Type.small).foregroundStyle(TabTheme.read.ink)
                  })),
        GuideSign(id: "readtime", meaning: "How long an article takes to read; shown once its clean copy is made.",
                  mark: AnyView(Text("6 min").font(Type.small).foregroundStyle(Paper.inkSoft))),
        GuideSign(id: "progress", meaning: "How far you have read an article; “Read to the end” once finished.",
                  mark: AnyView(HStack(spacing: 6) {
                      ProgressLine(value: 0.4).frame(width: 44)
                      Text("40 % read").font(.footnote).foregroundStyle(TabTheme.read.ink)
                  }.environment(\.theme, .read))),
        GuideSign(id: "place", meaning: "Where in the text you kept a thought, in plain words; tap it to go back there.",
                  mark: AnyView(HStack(spacing: 5) {
                      Text("at 35 %").font(Type.badge)
                  }
                  .foregroundStyle(TabTheme.read.ink)
                  .padding(.horizontal, 9).padding(.vertical, 6)
                  .background(Capsule().fill(TabTheme.read.soft)))),
        GuideSign(id: "read", meaning: "Indigo: Read, the tab of articles and pages. This colour means Read only.",
                  mark: AnyView(Glyph(art: GlyphArt.read, size: 24).foregroundStyle(TabTheme.read.accent))),
        GuideSign(id: "tabs", meaning: "Colours of the tabs: green Watch, indigo Read, ochre Library, purple Topics, blue Find, slate Settings.",
                  mark: AnyView(HStack(spacing: 3) {
                      ForEach([TabTheme.watch, .read, .library, .topics, .find, .settings], id: \.accent) { t in
                          Circle().fill(t.accent).frame(width: 14, height: 14)
                      }
                  })),
        GuideSign(id: "circle", meaning: "In this guide: a numbered circle matches the line with the same number.",
                  mark: AnyView(GuideNumber(n: 1))),
    ]
}
