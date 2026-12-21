import XCTest

/// Two tests to begin with, and one more added at a time.
///
/// Every control is found by its accessibility identifier — never by the words
/// on it — so rewording a button can never turn the suite red. The same file
/// runs on the iPhone simulator and on the Mac.
final class WatchLaterUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    private func launch(seeded: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uiTesting"]          // a fresh, throwaway list, no network
        if seeded { app.launchArguments += ["-seed"] }  // three videos of known lengths
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement? {
        for q in [app.buttons[id], app.otherElements[id], app.staticTexts[id], app.textFields[id]] where q.exists {
            return q
        }
        return nil
    }

    private func waitFor(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = 20) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element(app, id) != nil { return true }
            usleep(200_000)
        }
        // Facts before theories: when a wait fails, say what WAS on screen.
        // The Mac's menu bar alone fills pages, so show the windows only.
        let windows = app.windows.allElementsBoundByIndex
        print("WL-TREE (waiting for \(id)): \(windows.count) window(s)")
        for w in windows.prefix(3) { print(String(w.debugDescription.prefix(4000))) }
        return false
    }

    /// Taps once it is there and hittable; a control that is on screen but
    /// reports itself unhittable is tapped where it is.
    /// A control below the fold exists but is not hittable, and a tap at its
    /// coordinate lands off screen and does nothing (test 3 found that out) —
    /// so scroll until it is really there, and only then tap.
    #if os(macOS)
    private var macWheel: CGFloat = -300
    #endif

    private func tap(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = 20, line: UInt = #line) {
        var deadline = Date().addingTimeInterval(timeout)
        var scrolls = 0
        while Date() < deadline {
            if let e = element(app, id) {
                // A row half under the tab bar counts as hittable, but the click
                // lands on the bar (CI 21 Dec 2026, Mac: "How it works" sat under
                // it and the click opened Library) — so it is scrolled clear first.
                // Mac only, and only with no sheet open (a sheet covers the bar).
                #if os(macOS)
                let bar = id.hasPrefix("tab-") || scrolls >= 12 || app.sheets.count > 0
                    ? nil : element(app, "tab-watch")?.frame
                let underBar = bar.map { e.frame.maxY > $0.minY - 2 } ?? false
                #else
                let underBar = false
                #endif
                if e.isHittable && !underBar { e.tap(); return }
                // The tab bar never scrolls; the Mac calls its buttons "not
                // hittable" anyway (CI 2026-09-28), so click where they are.
                if id.hasPrefix("tab-") {
                    e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    return
                }
                if scrolls < 12 {
                    #if os(macOS)
                    // A swipe does not scroll on the Mac (CI 2026-09-28: "Link to…"
                    // sat under the card sheet's edge). Scroll the view that holds
                    // the control — the sheet's, not the window's behind it — and
                    // if it did not move, the wheel goes the other way.
                    let holder = app.scrollViews.containing(.any, identifier: id).allElementsBoundByIndex.last
                        ?? app.scrollViews.firstMatch
                    let before = e.frame.minY
                    holder.scroll(byDeltaX: 0, deltaY: macWheel)
                    if abs(e.frame.minY - before) < 1 { macWheel = -macWheel }
                    #else
                    // The scroll view that HOLDS the control: "the first one" was
                    // sometimes one lying off screen (x −426), so the swipe failed
                    // and the time ran out (flaky on CI and locally, 2026-09-28).
                    let holder = app.scrollViews.containing(.any, identifier: id).allElementsBoundByIndex
                        .last { $0.frame.minX > -1 && $0.frame.minX < app.frame.maxX }
                    if let holder { holder.swipeUp(velocity: .slow) } else { app.swipeUp() }
                    #endif
                    scrolls += 1
                    // Each scroll earns its own time: on a slow CI runner one
                    // look at the screen took 4–8 s, and a 20 s budget ran out
                    // after a single scroll (TestFlight run 36426324363).
                    deadline = max(deadline, Date().addingTimeInterval(15))
                    continue
                }
                e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                return
            }
            usleep(200_000)
        }
        let windows = app.windows.allElementsBoundByIndex
        print("WL-TREE (tapping \(id)): \(windows.count) window(s)")
        for w in windows.prefix(2) { print(String(w.debugDescription.suffix(5000))) }
        XCTFail("nothing with identifier \(id)", line: line)
    }

    /// Tap, then wait for what the tap should bring. On a slow runner a tap can
    /// land while the list redraws (right after typing) and be lost — the same
    /// tap by hand works — so a lost tap is tried again, at most three times.
    private func tap(_ app: XCUIApplication, _ id: String, bringing next: String, line: UInt = #line) -> Bool {
        for _ in 0..<3 {
            tap(app, id, line: line)
            if waitFor(app, next, timeout: 8) { return true }
            if absent(app, id) { break }
        }
        return waitFor(app, next, timeout: 5)
    }

    private func absent(_ app: XCUIApplication, _ id: String) -> Bool { element(app, id) == nil }

    /// A picture kept in the test results, to look at a screen no one can see
    /// (the Mac runner's).
    private func keepPicture(_ name: String) {
        sleep(1)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func waitForAbsence(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if absent(app, id) { return true }
            usleep(200_000)
        }
        return false
    }

    /// Test 1 — a fresh list says so, and the one big button is there.
    func testAFreshListSaysNothingIsWaiting() {
        let app = launch(seeded: false)
        XCTAssertTrue(waitFor(app, "wl-add"), "the Add button is the app's one main action")
        XCTAssertTrue(waitFor(app, "wl-empty"), "an empty list says so instead of showing nothing")
    }

    /// Test 2 — the thing the app is for: "I have five minutes" shows only what fits.
    func testFiveMinutesShowsOnlyWhatFits() {
        let app = launch(seeded: true)
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfour000"), "the seeded list should be on screen")
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfifty00"))

        tap(app, "wl-bucket-five")
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfour000"), "a four-minute video fits five minutes")
        XCTAssertTrue(absent(app, "wl-open-seed-seedfifteen"), "fifteen minutes does not")
        XCTAssertTrue(absent(app, "wl-open-seed-seedfifty00"), "nor does fifty")

        tap(app, "wl-bucket-twenty")
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfifteen"), "twenty minutes takes the fifteen back in")
        XCTAssertTrue(absent(app, "wl-open-seed-seedfifty00"))
    }

    /// Test 3 — the knowledge base's first brick: open a card, mark a moment,
    /// and the mark is there, at its time, beside the two it already had.
    func testMarkingAMomentKeepsIt() {
        let app = launch(seeded: true)
        tap(app, "wl-open-seed-seedfifteen")
        XCTAssertTrue(waitFor(app, "wl-mark-jump-1"), "the page shows the two seeded marks")
        XCTAssertTrue(absent(app, "wl-mark-jump-2"))

        // Pressed with nothing in it, the button says what is missing.
        tap(app, "wl-mark-add")
        XCTAssertTrue(waitFor(app, "wl-mark-missing"), "an empty mark is refused with a reason")

        tap(app, "wl-mark-time")
        app.typeText("12:34")
        tap(app, "wl-mark-text")
        // Return adds the mark — on a phone the keyboard hides the Mark button,
        // and CI's iPhone failed exactly there when this pressed the button.
        app.typeText("The bit about window layouts\n")

        XCTAssertTrue(waitFor(app, "wl-mark-jump-2"), "the new mark is listed, after 6:52 by its time")
        XCTAssertTrue(absent(app, "wl-mark-missing"), "and the reason is gone")
    }

    /// Test 4 — the tabs: a card ticked on Watch leaves Watch and turns up in
    /// the Library tab.
    func testATickedCardMovesToTheLibraryTab() {
        let app = launch(seeded: true)
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfour000"), "the four-minute video waits on Watch")
        tap(app, "wl-tick-seed-seedfour000")
        XCTAssertTrue(waitForAbsence(app, "wl-open-seed-seedfour000"), "ticked, it leaves Watch")

        tap(app, "tab-library")
        XCTAssertTrue(waitFor(app, "wl-screen-library"), "the Library tab opens")
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfour000"), "and the ticked video is in it")
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedlecture"), "beside what was there already")
    }

    /// Test 5 — Finding: words that were only SAID in a video (its seeded
    /// transcript), never written anywhere, find it, and the result opens the
    /// video's page.
    func testFindSearchesWhatWasSaid() {
        let app = launch(seeded: true)
        tap(app, "tab-find")
        XCTAssertTrue(waitFor(app, "wl-screen-find"), "the Find tab opens")
        tap(app, "wl-find-field")
        app.typeText("changes everything")
        // "changes everything" is written nowhere — no title, tag, mark or note has it.
        // Only the seeded transcript of the fifteen-minute video says it.
        XCTAssertTrue(waitFor(app, "wl-hit-seed-seedfifteen"), "the video that said it is found")
        XCTAssertTrue(absent(app, "wl-hit-seed-seedfour000"), "the others never said it")
        XCTAssertTrue(tap(app, "wl-hit-seed-seedfifteen", bringing: "wl-said-toggle"),
                      "the video's page opens, with What was said")
    }

    /// Test 6 — Connecting: link one card to another, walk to it, and the
    /// other card shows the link back; the back button returns.
    func testALinkConnectsBothCards() {
        let app = launch(seeded: true)
        tap(app, "wl-open-seed-seedfifteen")
        XCTAssertTrue(absent(app, "wl-conn-seed-seedfour000"), "nothing is connected yet")
        XCTAssertTrue(tap(app, "wl-link-add", bringing: "wl-link-pick-seed-seedfour000"), "the picker lists the others")
        XCTAssertTrue(tap(app, "wl-link-pick-seed-seedfour000", bringing: "wl-conn-seed-seedfour000"),
                      "the linked card is listed")

        XCTAssertTrue(tap(app, "wl-conn-seed-seedfour000", bringing: "wl-item-back"), "the linked card opens, with a way back")
        XCTAssertTrue(waitFor(app, "wl-conn-seed-seedfifteen"), "and it links back by itself")

        XCTAssertTrue(tap(app, "wl-item-back", bringing: "wl-link-remove-seed-seedfour000"),
                      "back on the first card, the link is its own")
        XCTAssertTrue(absent(app, "wl-item-back"), "at the start of the trail there is no back")
    }

    /// Test 7 — Learning more: old marks come back in Library's "Look again";
    /// answered, they are done for today and the invitation goes away.
    func testLookAgainBringsOldMarksBack() {
        let app = launch(seeded: true)
        tap(app, "tab-library")
        XCTAssertTrue(tap(app, "wl-review-start", bringing: "wl-review-mark-0"), "the first old mark comes back")
        XCTAssertTrue(tap(app, "wl-review-remember", bringing: "wl-review-mark-1"), "then the second")
        XCTAssertTrue(tap(app, "wl-review-remember", bringing: "wl-review-done"), "two marks, then done for today")
        XCTAssertTrue(tap(app, "wl-review-finish", bringing: "wl-screen-library"))
        XCTAssertTrue(waitForAbsence(app, "wl-review-start"), "nothing more to look again at today")
    }

    /// Test 8 — In/out: Export to Obsidian writes the notes (into a throwaway
    /// vault in a test run); a second export finds nothing new to write.
    func testExportToObsidianWritesOnceThenKeepsStill() {
        let app = launch(seeded: true)
        tap(app, "tab-settings")
        XCTAssertTrue(tap(app, "wl-set-obsidian", bringing: "wl-obsidian-written"), "the notes are written")
        tap(app, "wl-set-obsidian")
        XCTAssertTrue(waitFor(app, "wl-obsidian-nothing"), "the same list again: nothing new to write")
        XCTAssertEqual(app.descendants(matching: .any)["wl-obsidian-nothing"].value as? String, "vault still",
                       "nothing new: not even the bookkeeping file is rewritten (0.9.1)")
    }

    /// Test 9 — a card's page uses the room it has: on the Mac (its own big
    /// window) the video and the notes go side by side; on the phone, one column.
    func testACardPageUsesTheRoomItHas() {
        let app = launch(seeded: true)
        tap(app, "wl-open-seed-seedfifteen")
        #if os(macOS)
        XCTAssertTrue(waitFor(app, "wl-layout-wide"), "the Mac shows the video and the notes side by side")
        keepPicture("card-window-day")
        app.terminate()
        app.launchArguments += ["-AppleInterfaceStyle", "Dark"]
        app.launch()
        tap(app, "wl-open-seed-seedfifteen")
        XCTAssertTrue(waitFor(app, "wl-layout-wide"), "and by night")
        keepPicture("card-window-night")
        #else
        XCTAssertTrue(waitFor(app, "wl-layout-narrow"), "the phone keeps one column")
        #endif
        XCTAssertTrue(waitFor(app, "wl-mark-text"), "marking is there either way")
    }

    /// Test 10 — a watched card can be marked unwatched again (2026-11-02:
    /// "I need a way to take away the watched tag"): the button says so, and
    /// the card goes back from the Library to Watch.
    func testAWatchedCardCanBeMarkedUnwatched() {
        let app = launch(seeded: true)
        tap(app, "wl-tick-seed-seedfour000")
        XCTAssertTrue(waitForAbsence(app, "wl-open-seed-seedfour000"), "ticked, it leaves Watch")
        tap(app, "tab-library")
        XCTAssertTrue(waitFor(app, "wl-untick-seed-seedfour000"), "the watched card offers a way back")
        XCTAssertEqual(element(app, "wl-untick-seed-seedfour000")?.label, "Mark as unwatched",
                       "and says plainly what it does")
        tap(app, "wl-untick-seed-seedfour000")
        XCTAssertTrue(waitForAbsence(app, "wl-untick-seed-seedfour000"), "unwatched, it leaves the Library")
        tap(app, "tab-watch")
        XCTAssertTrue(waitFor(app, "wl-tick-seed-seedfour000"), "and waits on Watch again, unwatched")
    }

    /// Test 12 (0.11) — Read later: articles wait in Read, not on Watch, and
    /// one opens as a clean reading page with its own main button.
    func testReadTabOpensAnArticle() {
        let app = launch(seeded: true)
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfour000"), "Watch shows what plays")
        XCTAssertTrue(absent(app, "wl-open-seed-article"), "an article is not on Watch")
        tap(app, "tab-read")
        XCTAssertTrue(waitFor(app, "wl-screen-read"), "the Read tab opens")
        tap(app, "wl-open-seed-article")
        XCTAssertTrue(waitFor(app, "wl-reader-text"), "the article opens as clean text")
        XCTAssertTrue(waitFor(app, "wl-mark-at-0"), "and the thought kept at its place in the text")
        #if os(iOS)
        XCTAssertTrue(waitFor(app, "wl-reader-done"), "and Done reading at hand")
        #endif
    }

    /// Test 13 (0.12) — Short reads: the Read tab has All and Under 5 min,
    /// found by their identifiers.
    func testReadTabHasShortReadFilters() {
        let app = launch(seeded: true)
        tap(app, "tab-read")
        XCTAssertTrue(waitFor(app, "wl-read-short"), "Under 5 min is there")
        XCTAssertTrue(waitFor(app, "wl-read-all"), "and All beside it")
    }

    /// Test 11 (0.10) — How it works is a picture guide: parts with pictures that
    /// open bigger, and "Signs in this app" at the end. Found by identifiers only.
    func testHowItWorksShowsPicturesAndSigns() {
        let app = launch(seeded: true)
        tap(app, "tab-settings")
        // Buttons only: on the Mac a container with an identifier is not findable
        // (CI 15 Dec 2026: guide-part-0 never showed there), a button is.
        let opened = tap(app, "wl-set-how", bringing: "guide-picture-watch")
        if !opened {
            // Facts for a red run: every line of the tree that names the guide or a sheet.
            let lines = app.debugDescription.split(separator: "\n")
            print("WL-GUIDE-TREE \(lines.count) lines")
            for l in lines where l.contains("guide") || l.contains("Sheet") || l.contains("How it works") || l.contains("Window") {
                print("WL-GUIDE " + String(l.prefix(300)))
            }
        }
        XCTAssertTrue(opened, "the guide opens with its first picture")
        XCTAssertTrue(tap(app, "guide-picture-watch", bringing: "guide-viewer-done"), "a tap on a picture shows the part bigger")
        tap(app, "guide-viewer-done")
        XCTAssertTrue(waitForAbsence(app, "guide-viewer-done"), "Done closes the bigger view")
        #if os(iOS)
        tap(app, "guide-sign-pick")
        XCTAssertTrue(waitFor(app, "guide-sign-tick"), "Signs in this app lists the marks, the tick among them")
        #endif
    }

    // MARK: Guide pictures (0.10) — not a test of the app; it takes the pictures.

    /// Where a circle goes on an element: left of its words, on its middle, or its top edge.
    private enum GuideSpot { case leading, center, top, trailing, below }

    /// One picture of How it works. Only when asked: `TEST_RUNNER_GUIDE_SHOTS=<folder>`.
    /// Writes `<name>.png` (the whole screen) and `<name>.json` — the cut-out the guide
    /// shows (`crop`: x, y, width, height) and the numbered circles (`marks`: n, x, y), in
    /// screen points. `tools/guide-pictures.py` turns a day run and a night run into the
    /// app's pictures (recipe of AMS Packing 0.131).
    private func guideShot(_ app: XCUIApplication, _ name: String, top: CGFloat, bottom: CGFloat,
                           circles: [(Int, String, GuideSpot)] = [], points: [(Int, CGPoint)] = []) {
        guard let dir = ProcessInfo.processInfo.environment["GUIDE_SHOTS"], !dir.isEmpty else { return }
        usleep(900_000)
        let screen = app.windows.firstMatch.frame
        let low = max(54, top), high = min(screen.maxY, bottom)
        var marks: [[Double]] = []
        for (n, id, spot) in circles {
            guard let e = element(app, id), e.frame.midY > low, e.frame.midY < high else {
                print("GUIDE-SHOT \(name): circle \(n) (\(id)) not on screen"); continue
            }
            let f = e.frame
            let p: CGPoint
            switch spot {
            case .leading: p = CGPoint(x: f.minX - 10, y: f.midY)
            case .center: p = CGPoint(x: f.midX, y: f.midY)
            case .top: p = CGPoint(x: f.midX, y: f.minY)
            case .trailing: p = CGPoint(x: f.maxX + 10, y: f.midY)
            case .below: p = CGPoint(x: f.midX, y: f.maxY + 8)
            }
            marks.append([Double(n), Double(max(11, min(screen.maxX - 11, p.x))), Double(p.y)])
        }
        for (n, p) in points { marks.append([Double(n), Double(p.x), Double(p.y)]) }
        marks.sort { $0[0] < $1[0] }
        let folder = URL(fileURLWithPath: dir)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
        let json: [String: Any] = ["crop": [0, Double(low), Double(screen.width), Double(high - low)], "marks": marks]
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) {
            try? data.write(to: folder.appendingPathComponent("\(name).json"))
        }
        print("GUIDE-SHOT \(name) \(Int(low))–\(Int(high)) · \(marks.count) circles")
    }

    private func frame(_ app: XCUIApplication, _ id: String) -> CGRect {
        element(app, id)?.frame ?? .zero
    }

    /// Every picture of How it works. Skipped unless GUIDE_SHOTS is set. iPhone only.
    func testGuidePictures() throws {
        #if os(macOS)
        throw XCTSkip("the guide's pictures are taken on the iPhone")
        #else
        try XCTSkipIf((ProcessInfo.processInfo.environment["GUIDE_SHOTS"] ?? "").isEmpty, "only when taking the guide's pictures")
        var app = launch(seeded: true)
        func fresh() { app.terminate(); app = launch(seeded: true) }

        // Watch: the top of the list.
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedfour000"))
        guideShot(app, "watch", top: frame(app, "wl-screen-watch").minY - 8,
                  bottom: frame(app, "wl-title-seed-seedfifty00").maxY + 8, circles: [
                    (1, "wl-bucket-five", .top), (2, "wl-plan", .leading),
                    (3, "wl-open-seed-seedfifty00", .center)])

        // A card: picked and pinned (filled), Together off.
        tap(app, "wl-pin-seed-seedfour000")
        tap(app, "wl-pick-seed-seedfour000")
        usleep(800_000)
        // Bring the card up, clear of the Add button and the tab bar.
        // 0.11: by how far it has to go (Watch got shorter when articles moved
        // to Read), slowly, so the card stops with its corner buttons in view.
        let lift = frame(app, "wl-open-seed-seedfour000").minY - 110
        if lift > 10 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -lift)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        usleep(1_200_000)
        let pic = frame(app, "wl-open-seed-seedfour000")
        guideShot(app, "card", top: pic.minY - 8, bottom: frame(app, "wl-bin-seed-seedfour000").maxY + 12, circles: [
            (1, "wl-pick-seed-seedfour000", .below), (2, "wl-pin-seed-seedfour000", .below),
            (3, "wl-pair-seed-seedfour000", .top), (4, "wl-length-seed-seedfour000", .top),
            (5, "wl-note-seed-seedfour000", .leading), (6, "wl-tick-seed-seedfour000", .leading),
            (7, "wl-tag-seed-seedfour000", .center), (8, "wl-bin-seed-seedfour000", .leading)])

        // A card's own page.
        fresh()
        tap(app, "wl-open-seed-seedfifteen")
        XCTAssertTrue(waitFor(app, "wl-mark-jump-1"))
        let title = frame(app, "wl-item-title")
        guideShot(app, "page", top: title.minY - 250,
                  bottom: frame(app, "wl-mark-row-1").maxY + 10, circles: [
                    (2, "wl-mark-add", .leading), (3, "wl-mark-jump-0", .leading)],
                  points: [(1, CGPoint(x: title.midX + 60, y: title.minY - 130))])

        // Read (0.11): the list with its progress lines, then the end of an
        // article — a thought kept at its place, and the bar to keep or finish.
        fresh()
        tap(app, "tab-read")
        XCTAssertTrue(waitFor(app, "wl-open-seed-bread"))
        // 0.12: the filters, and "6 min" on the long read (bread).
        guideShot(app, "read", top: frame(app, "wl-screen-read").minY - 8,
                  bottom: frame(app, "wl-open-seed-bread").maxY + 8, circles: [
                    (1, "wl-read-short", .trailing), (2, "wl-open-seed-article", .leading),
                    (3, "wl-read-progress-seed-walk", .leading)])
        tap(app, "wl-open-seed-article")
        XCTAssertTrue(waitFor(app, "wl-reader-text"))
        let bar = frame(app, "wl-reader-progress")
        for _ in 0..<12 {
            let m = frame(app, "wl-mark-at-0")
            if m.height > 0, m.maxY < bar.minY - 20 { break }
            app.swipeUp(velocity: .slow); usleep(500_000)
        }
        // Then a slow drag (no fling) so the kept thought sits just above the bar.
        let gap = bar.minY - 30 - frame(app, "wl-mark-at-0").maxY
        if gap > 10 {
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: 250))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: gap)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
            usleep(800_000)
        }
        let heading = app.staticTexts["When it goes wrong"].frame
        guideShot(app, "read~2", top: heading.minY - 12, bottom: frame(app, "wl-reader-done").maxY + 10, circles: [
                    (5, "wl-mark-at-0", .leading), (6, "wl-reader-keep", .top), (7, "wl-reader-done", .top)],
                  points: [(4, CGPoint(x: heading.maxX + 28, y: heading.midY))])

        // Library, then Learn on the seeded lecture.
        fresh()
        tap(app, "tab-library")
        XCTAssertTrue(waitFor(app, "wl-open-seed-seedlecture"))
        guideShot(app, "library", top: frame(app, "wl-screen-library").minY - 8,
                  bottom: frame(app, "wl-open-seed-seedlecture").maxY + 10, circles: [
                    (1, "wl-review-start", .leading), (2, "wl-open-seed-seedlecture", .leading),
                    (3, "wl-untick-seed-seedlecture", .below)])
        tap(app, "wl-open-seed-seedlecture")
        XCTAssertTrue(waitFor(app, "wl-item-title"))
        for _ in 0..<6 where !(element(app, "wl-learn-q-1")?.isHittable ?? false) {
            app.swipeUp(velocity: .slow); usleep(500_000)
        }
        let summary = frame(app, "wl-learn-summary")
        guideShot(app, "learn", top: summary.minY - 60, bottom: frame(app, "wl-learn-q-1").maxY + 10, circles: [
            (1, "wl-learn-summary", .top), (2, "wl-learn-q-0", .leading)])

        // Topics.
        fresh()
        tap(app, "tab-topics")
        XCTAssertTrue(waitFor(app, "wl-screen-topics"))
        let firstTopic = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wl-topic-'")).firstMatch
        guideShot(app, "topics", top: frame(app, "wl-screen-topics").minY - 8,
                  bottom: firstTopic.exists ? firstTopic.frame.maxY + 140 : 520, circles: [
                    (1, firstTopic.identifier, .top)])

        // Find.
        fresh()
        tap(app, "tab-find")
        tap(app, "wl-find-field")
        app.typeText("hyper")
        XCTAssertTrue(waitFor(app, "wl-hit-seed-seedfifteen"))
        app.swipeDown(velocity: .slow)   // the keyboard away
        usleep(800_000)
        guideShot(app, "find", top: frame(app, "wl-screen-find").minY - 8,
                  bottom: frame(app, "wl-hit-seed-seedfifteen").maxY + 10, circles: [
                    (1, "wl-find-field", .top), (2, "wl-find-where-everywhere", .top),
                    (3, "wl-hit-seed-seedfifteen", .leading)])

        // Settings.
        fresh()
        tap(app, "tab-settings")
        XCTAssertTrue(waitFor(app, "wl-screen-settings"))
        guideShot(app, "settings", top: frame(app, "wl-screen-settings").minY - 8,
                  bottom: frame(app, "wl-set-links").maxY + 8, circles: [
                    (1, "wl-set-place", .leading), (2, "wl-set-vault", .leading)])
        #endif
    }
}
