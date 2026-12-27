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

    func testAddedNoteIsListed() throws {
        launch(screen: "notes")
        let addNote = element("addNote")
        XCTAssertTrue(addNote.waitForExistence(timeout: 10), "The notes panel should have an Add note button")
        addNote.tap()

        let text = "Check the second source"
        let noteText = element("noteText")
        XCTAssertTrue(noteText.waitForExistence(timeout: 5), "Adding a note should show the note text field")
        noteText.tap()
        noteText.typeText(text)

        element("saveNote").tap()

        let listed = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 5), "The saved note should appear in the list")
    }

    func testFocusPanelTogglesABan() throws {
        launch(screen: "focus")
        let firstSwitch = app.switches.firstMatch
        XCTAssertTrue(firstSwitch.waitForExistence(timeout: 10), "The focus panel should list bans as switches")
        let before = String(describing: firstSwitch.value)
        // The middle of the row is its label, so tap the switch itself.
        firstSwitch.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let after = String(describing: firstSwitch.value)
        XCTAssertNotEqual(before, after, "Tapping a ban should change its switch")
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

    /// A large iPhone on its side has the regular width of iPhone Duo's inner display: page and panel side by side.
    func testWideLayoutShowsPageAndPanelTogether() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        for screen in ["page", "notes", "assistant", "focus", "start", "typing", "tabs"] {
            launch(screen: screen)
            XCTAssertTrue(element("address").waitForExistence(timeout: 15) || element("newTab").exists)
            sleep(4)
            save("wide-\(screen)")
        }
        launch(screen: "notes")
        let addNote = element("addNote")
        guard addNote.waitForExistence(timeout: 15) else { return XCTFail("The notes panel should be open") }
        try XCTSkipIf(app.windows.firstMatch.horizontalSizeClass != .regular, "Not a wide layout")
        XCTAssertTrue(app.webViews.firstMatch.isHittable, "The page should stay usable beside the panel")
        XCTAssertGreaterThan(addNote.frame.minX, app.webViews.firstMatch.frame.midX, "The panel should be beside the page")
    }
}
