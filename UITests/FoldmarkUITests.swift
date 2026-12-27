import XCTest

/// Runs Foldmark with the `-demo` launch argument: in-memory stores and a bundled sample page.
/// `-screen <name>` opens one screen at launch (start, page, notes, assistant, focus, blocked, tabs).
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

    /// Any element with this accessibility identifier, whatever its type.
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func testAddressScreenAcceptsTyping() throws {
        launch()
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 10), "The address bar should be on the start screen")
        address.tap()

        let field = element("addressField")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Tapping the address bar should show the address field")
        field.typeText("example.org")
        let typed = field.value as? String ?? ""
        XCTAssertTrue(typed.contains("example.org"), "The field should show what was typed, got \"\(typed)\"")
    }

    func testAddedNoteIsListed() throws {
        launch(screen: "notes")
        let notes = element("notes")
        if notes.waitForExistence(timeout: 5) { notes.tap() }

        let addNote = element("addNote")
        XCTAssertTrue(addNote.waitForExistence(timeout: 10), "The notes panel should have an Add note button")
        addNote.tap()

        let text = "Check the second source"
        let noteText = element("noteText")
        XCTAssertTrue(noteText.waitForExistence(timeout: 5), "Adding a note should show the note text field")
        noteText.tap()
        noteText.typeText(text)

        element("saveNote").tap()

        let listed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 5), "The saved note should appear in the list")
    }

    func testFocusPanelTogglesABan() throws {
        launch(screen: "focus")
        let panel = element("focusPanel")
        if panel.waitForExistence(timeout: 5) { panel.tap() }

        let firstSwitch = app.switches.firstMatch
        XCTAssertTrue(firstSwitch.waitForExistence(timeout: 10), "The focus panel should list bans as switches")
        let before = String(describing: firstSwitch.value)
        firstSwitch.tap()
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

        XCTAssertTrue(element("addressField").waitForExistence(timeout: 10) || element("address").waitForExistence(timeout: 5),
                      "A new tab should open with an address bar")
    }
}
