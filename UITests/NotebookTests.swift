import XCTest

/// The notebook, beside the page and on its own. Runs with the phone open and closed.
final class NotebookTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ screen: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-screen", screen]
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func words(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Scrolls the notebook until something can be tapped.
    private func reach(_ target: XCUIElement, in area: String = "notebook") {
        for _ in 0..<6 where !(target.exists && target.isHittable) {
            element(area).swipeUp()
        }
    }

    override func tearDown() {
        let folder = URL(fileURLWithPath: "/tmp/foldmark-shots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("test-\(name.filter { $0.isLetter }).png"))
        super.tearDown()
    }

    func testSectionsFoldAndCanBeJumpedTo() throws {
        launch("sections")
        let summary = element("part-summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "Summaries should have their own section")
        XCTAssertTrue(words("The library stays open late").exists)
        summary.tap()
        XCTAssertTrue(words("The library stays open late").waitForNonExistence(timeout: 5), "Tapping a section should fold it")
        element("jump-summary").tap()
        XCTAssertTrue(words("The library stays open late").waitForExistence(timeout: 5), "Jumping to a section should open it")
        let jump = element("jump-highlights")
        for _ in 0..<3 where !jump.isHittable { element("jump-notes").swipeLeft() }
        jump.tap()
        let quote = words("six weeks of public comment")
        sleep(1)
        XCTAssertTrue(element("part-highlights").isHittable && quote.exists, "Highlights should scroll into view")
    }

    func testCommentAndTickATask() throws {
        launch("sections")
        XCTAssertTrue(element("part-summary").waitForExistence(timeout: 15))
        let comment = element("comment")
        // It can be there but behind the writing box.
        for _ in 0..<4 where comment.frame.maxY > element("composer").frame.minY {
            element("notebook").swipeUp(velocity: .slow)
            sleep(1)
        }
        comment.tap()
        let field = element("commentText")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Comment should open a box on the note")
        field.tap()
        field.typeText("Check this claim")
        element("commentSave").tap()
        XCTAssertTrue(app.staticTexts["Check this claim"].waitForExistence(timeout: 5), "The comment should be on the note")
        let task = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Call the library'")).firstMatch
        reach(task)
        XCTAssertEqual(task.value as? String, "To do")
        task.tap()
        XCTAssertEqual(task.value as? String, "Done", "Tapping a task should tick it")
    }

    func testEditorMakesALiveChecklist() throws {
        launch("notes")
        let composer = element("composer")
        XCTAssertTrue(composer.waitForExistence(timeout: 15))
        composer.tap()
        composer.typeText("Buy milk")
        element("composerExpand").tap()
        let editor = element("noteText")
        XCTAssertTrue(editor.waitForExistence(timeout: 8), "The editor should open with the draft")
        XCTAssertEqual(editor.value as? String, "Buy milk")
        element("format-task").tap()
        XCTAssertEqual(editor.value as? String, "- [ ] Buy milk")
        editor.typeText("\nBuy bread")
        XCTAssertEqual(editor.value as? String, "- [ ] Buy milk\n- [ ] Buy bread", "Return should start the next task")
        element("saveNote").tap()
        let task = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Buy bread'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 8), "The list should be in the notebook")
    }

    func testNewSection() throws {
        launch("sections")
        let arrange = element("arrange")
        XCTAssertTrue(arrange.waitForExistence(timeout: 15))
        sleep(3) // the page is still opening
        arrange.tap()
        app.buttons["New section"].firstMatch.tap()
        let name = element("sectionName")
        XCTAssertTrue(name.waitForExistence(timeout: 5), "The name should be typed in the new section itself")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        name.typeText("Sources\n")
        XCTAssertTrue(app.buttons["Go to Sources, 0"].waitForExistence(timeout: 5), "The new section should be in the row")
    }

    func testFullNotebook() throws {
        launch("allnotes")
        let ferry = words("Harbour ferry winter times")
        XCTAssertTrue(ferry.waitForExistence(timeout: 15), "Every page with notes should be listed")
        app.buttons["Folders"].firstMatch.tap()
        XCTAssertTrue(words("Town council").waitForExistence(timeout: 5), "Folders should be listed")
        XCTAssertTrue(words("Nature").exists, "So should folders inside folders")
        element("newFolder").tap()
        let name = element("folderName")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Kitchen")
        element("saveName").tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        for _ in 0..<4 where !element("group-Kitchen").exists { element("group-Town council").swipeUp() }
        XCTAssertTrue(element("group-Kitchen").exists, "A new folder should be listed")
        for _ in 0..<4 where !element("tag-council").isHittable { element("group-Kitchen").swipeDown() }
        element("tag-council").tap()
        XCTAssertTrue(ferry.waitForNonExistence(timeout: 5), "A tag should narrow the list down")
        words("Council budget papers").tap()
        let add = element("newNote")
        XCTAssertTrue(add.waitForExistence(timeout: 8), "A page should open with its notes")
        XCTAssertTrue(words("Reserve fund is on page 12").waitForExistence(timeout: 5))
        add.tap()
        let editor = element("noteText")
        XCTAssertTrue(editor.waitForExistence(timeout: 8), "New note should open the editor over the notebook")
        editor.typeText("Ask about #council reserves")
        element("saveNote").tap()
        XCTAssertTrue(words("Ask about").waitForExistence(timeout: 8), "The note should be on the page")
    }

    /// Wikipedia, then birds, then owls, worked out from the pages.
    func testTopicsNest() throws {
        launch("allnotes")
        let owls = element("group-Owl")
        XCTAssertTrue(owls.waitForExistence(timeout: 15), "Owls should have a group inside birds")
        let site = element("group-Wikipedia"), birds = element("group-Bird")
        XCTAssertTrue(site.exists && birds.exists)
        XCTAssertLessThan(site.frame.minY, birds.frame.minY)
        XCTAssertLessThan(birds.frame.minY, owls.frame.minY)
        words("Snowy owl").tap()
        XCTAssertTrue(element("notebookTrail").waitForExistence(timeout: 8), "The page should say where it is")
        XCTAssertEqual(element("notebookTrail").label, "In Wikipedia, Bird, Owl")
        // Closed, the page covers the list. The browser underneath has a Notebook button too, so not that one.
        if !birds.exists || !birds.isHittable { app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch.tap() }
        XCTAssertTrue(birds.waitForExistence(timeout: 5))
        sleep(1)
        birds.tap()
        XCTAssertTrue(owls.waitForNonExistence(timeout: 5), "Closing birds should put owls away too")
    }
}
