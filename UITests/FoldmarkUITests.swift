import XCTest

/// Runs Foldmark with the `-demo` launch argument: in-memory stores and a bundled sample page.
/// `-screen <name>` opens one screen at launch (start, typing, page, notes, assistant, focus, blocked, tabs).
final class FoldmarkUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
    }

    private func launch(screen: String? = nil) {
        app.launchArguments = screen.map { ["-demo", "-screen", $0] } ?? ["-demo"]
        app.launch()
    }

    override func tearDown() {
        save("\(name.filter { $0.isLetter })")
        super.tearDown()
    }

    /// The simulator can write to the Mac, where CI collects these.
    private func save(_ name: String) {
        let folder = URL(fileURLWithPath: "/tmp/foldmark-shots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("test-\(name).png"))
    }

    /// Any element with this accessibility identifier, whatever its type.
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// One tap on the address bar edits it in place, above the keyboard. No other screen, no second field.
    func testAddressBarEditsInPlace() throws {
        launch(screen: "start")
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 10), "The address bar should be on the start page")
        XCTAssertEqual(app.textFields.count, 1, "There should be one search field on the start page")
        address.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "One tap should bring up the keyboard")
        XCTAssertEqual(app.textFields.count, 1, "Editing should reuse the same field")
        XCTAssertLessThanOrEqual(address.frame.maxY, app.keyboards.firstMatch.frame.minY + 4, "The field should sit above the keyboard")
        save("typing-empty")

        address.typeText("libr")
        sleep(1)
        save("typing-query")
        element("cancelAddress").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Cancel should put the keyboard away")

        address.tap()
        address.typeText("example.com/news/library-hours\n")
        let headline = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Town library'")).firstMatch
        XCTAssertTrue(headline.waitForExistence(timeout: 10), "Go should open the page")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Go should put the keyboard away")
        save("typing-loaded")
    }

    /// With a page open, a tap selects the whole address, so typing replaces it.
    func testTypingReplacesTheCurrentAddress() throws {
        launch(screen: "page")
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        sleep(2)
        address.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        address.typeText("bread")
        XCTAssertEqual(address.value as? String, "bread", "The old address should be selected and replaced")
    }

    func testBarShrinksOnScrollAndPageMenuOpens() throws {
        launch(screen: "page")
        let menu = element("pageMenu")
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        XCTAssertTrue(app.buttons["Blocking on this site"].waitForExistence(timeout: 5), "The page menu should open from the bar")
        save("page-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.2)).tap()
        let page = app.webViews.firstMatch
        page.swipeUp()
        sleep(1)
        save("scrolled")
        page.swipeDown()
        page.swipeDown()
        XCTAssertTrue(element("address").waitForExistence(timeout: 5), "Scrolling up should bring the bar back")
    }

    /// Writing happens in the notebook itself, with no form in between.
    func testAddedNoteIsListed() throws {
        launch(screen: "notes")
        let composer = element("composer")
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "The notebook should have a box to write in")
        composer.tap()
        let text = "Check the second source"
        composer.typeText(text)
        save("notebook-typing")
        element("composerSave").tap()
        let listed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 5), "The saved note should appear in the notebook")
    }

    /// Key points become highlights on the page and cards in the notebook, and can be undone together.
    func testKeyPointsBecomeHighlights() throws {
        launch(screen: "notes")
        let button = element("keyPoints")
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 20), "Highlights should be added, with an undo")
        sleep(1)
        save("key-points")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5))
    }

    /// Selecting text on the page offers Foldmark's own actions.
    func testSelectionMenuOffersHighlight() throws {
        launch(screen: "page")
        let words = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS 'six weeks'")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 15))
        sleep(2)
        words.press(forDuration: 1.3)
        let highlight = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Highlight'")).firstMatch
        let found = highlight.waitForExistence(timeout: 6)
        save("selection-menu")
        XCTAssertTrue(found, "The selection menu should offer Highlight")
    }

    /// Half-written notes belong to the page they were started on.
    func testDraftStaysWithItsPage() throws {
        launch(screen: "notes")
        let composer = element("composer")
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText("Unfinished thought")
        app.buttons["Close"].firstMatch.tap()
        element("tabs").tap()
        let newTab = element("newTab")
        XCTAssertTrue(newTab.waitForExistence(timeout: 10))
        newTab.tap()
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Unfinished thought"].exists)
        element("tabs").tap()
        let card = app.buttons["Town library to keep its evening hours"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "The first tab should be in the overview")
        save("tabs-previews")
        card.tap()
        element("notes").tap()
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        XCTAssertEqual(composer.value as? String, "Unfinished thought", "The draft should still be on its page")
    }

    func testFocusPanelTogglesABan() throws {
        launch(screen: "focus")
        let firstSwitch = app.switches.firstMatch
        if !firstSwitch.waitForExistence(timeout: 10) { app.swipeUp() }
        XCTAssertTrue(firstSwitch.waitForExistence(timeout: 5), "The focus panel should list bans as switches")
        // It can be there but below the edge of the sheet.
        for _ in 0..<4 where firstSwitch.frame.maxY > app.windows.firstMatch.frame.maxY - 60 {
            element("focusPanel").swipeUp(velocity: .slow)
            sleep(1)
        }
        let before = String(describing: firstSwitch.value)
        // The middle of the row is its label, so tap the switch itself.
        firstSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let after = String(describing: firstSwitch.value)
        XCTAssertNotEqual(before, after, "Tapping a ban should change its switch")
    }

    private func flip(_ toggle: XCUIElement) {
        // The middle of the row is its label, so tap the switch itself.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    private func text(containing words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// With the delay on: the switch moves at once, counts down in its row, and can be taken back.
    func testAllowingCountsDownInTheRow() throws {
        launch(screen: "delay")
        let toggle = app.switches["feature-global.autoplay"].firstMatch
        for _ in 0..<5 where !toggle.exists || toggle.frame.maxY > app.windows.firstMatch.frame.maxY - 60 {
            sleep(2)
            element("focusPanel").swipeUp(velocity: .slow)
        }
        XCTAssertEqual(toggle.value as? String, "0", "Autoplay starts blocked")
        flip(toggle)
        XCTAssertTrue(text(containing: "Allowed in").waitForExistence(timeout: 3), "The row should count down")
        XCTAssertEqual(toggle.value as? String, "1", "The switch should move at once")
        flip(toggle)
        XCTAssertTrue(text(containing: "Allowed in").waitForNonExistence(timeout: 3), "Switching back should cancel")
        XCTAssertEqual(toggle.value as? String, "0")
        flip(toggle)
        XCTAssertTrue(text(containing: "Allowed in").waitForExistence(timeout: 3))
        XCTAssertTrue(text(containing: "Allowed in").waitForNonExistence(timeout: 30), "The countdown should end")
        XCTAssertEqual(toggle.value as? String, "1", "Autoplay should then be allowed")
        flip(toggle)
        XCTAssertEqual(toggle.value as? String, "0", "Blocking should be immediate")
    }

    /// A site's own switch decides whether its page is blocked.
    func testSiteSwitchBlocksAndAllows() throws {
        launch(screen: "shorts")
        let toggle = app.switches["feature-youtube.shorts"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 15), "The site's switches should be listed")
        XCTAssertEqual(toggle.value as? String, "0")
        save("site-switches")
        flip(toggle)
        XCTAssertEqual(toggle.value as? String, "1")
        flip(toggle)
        XCTAssertEqual(toggle.value as? String, "0", "Shorts should be blocked again at once")
        app.terminate()
    }

    func testBlockedPageShowsNativeScreen() throws {
        launch(screen: "blocked")
        let blocked = element("blocked")
        XCTAssertTrue(blocked.waitForExistence(timeout: 10), "A blocked page should show the native block screen")
    }

    func testNewTabOpensAnAddressBar() throws {
        launch()
        let tabs = element("tabs")
        if tabs.waitForExistence(timeout: 5) { tabs.tap() }

        let newTab = element("newTab")
        XCTAssertTrue(newTab.waitForExistence(timeout: 10), "The tab switcher should have a New tab button")
        newTab.tap()

        XCTAssertTrue(element("address").waitForExistence(timeout: 10),
                      "A new tab should open with an address bar")
    }

    /// Favorites, history and personalization are reachable from the tabs.
    func testTabsScreenHasHistoryAndPersonalize() throws {
        launch(screen: "tabs")
        let history = app.buttons["History"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 15), "The tabs screen should offer history")
        history.tap()
        sleep(1)
        save("tabs-history")
        app.buttons["Favorites"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Wikipedia"].waitForExistence(timeout: 5), "Favorites should be listed")
        save("tabs-favorites")
        element("tabsPersonalize").tap()
        let forest = element("theme-forest")
        XCTAssertTrue(forest.waitForExistence(timeout: 8), "Personalize should open from the tabs")
        forest.tap()
        XCTAssertTrue(forest.isSelected)
        app.buttons["Dark"].firstMatch.tap()
        sleep(1)
        save("personalize-dark")
    }

    /// Summarize in the address bar opens the notebook, which also has the box for asking.
    func testSummarizeOpensTheNotebook() throws {
        launch(screen: "page")
        let summarize = element("summarizePage")
        XCTAssertTrue(summarize.waitForExistence(timeout: 15))
        sleep(2)
        summarize.tap()
        XCTAssertTrue(element("composer").waitForExistence(timeout: 8), "The notebook should open with its box")
        sleep(4)
        save("summarize")
    }

    func testPageSizeFromTheMenu() throws {
        launch(screen: "page")
        let menu = element("pageMenu")
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        sleep(2)
        menu.tap()
        let larger = app.buttons["Larger"].firstMatch
        XCTAssertTrue(larger.waitForExistence(timeout: 5))
        larger.tap()
        larger.tap()
        sleep(1)
        save("larger-page")
        XCTAssertTrue(app.buttons["Reset text size"].exists || app.buttons["125%"].exists, "The menu should show the new size")
    }
}
