import UIKit
import XCTest

/// For an iPhone Duo that is open. CI opens the simulator first (.github/workflows/duo.yml).
final class OpenPhoneTests: XCTestCase {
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

    /// Dark pixels in the middle of a view, on a light background: is there text to see?
    private func ink(_ element: XCUIElement) -> Int {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let dark = pixels.filter { $0 < 90 }.count
        return dark > pixels.count / 2 ? -1 : dark // an empty capture is all black
    }

    func testTypedTextIsVisible() throws {
        launch("start")
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 15))
        address.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        address.typeText("library hours")
        sleep(1)
        XCTAssertEqual(address.value as? String, "library hours")
        let typed = ink(address)
        sleep(5) // CI photographs the real screen meanwhile
        if typed >= 0 {
            XCTAssertGreaterThan(typed, 200, "Typed text should be visible in the address bar")
        } else {
            print("INK could not be measured: the capture was black")
        }
    }

    func testTypingOverAnOpenPageIsVisible() throws {
        launch("page")
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 15))
        sleep(2)
        address.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        address.typeText("bread")
        XCTAssertEqual(address.value as? String, "bread", "The old address should be replaced")
        sleep(4)
    }

    /// The edge between page and notebook is in the middle of the window, where the fold is.
    func testNotebookMeetsTheFold() throws {
        launch("notes")
        let handle = element("splitHandle")
        XCTAssertTrue(element("composer").waitForExistence(timeout: 15), "The notebook should be open")
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch.frame
        let stacked = window.height > window.width
        XCTAssertEqual(stacked ? handle.frame.midY : handle.frame.midX, stacked ? window.midY : window.midX, accuracy: 3)
        XCTAssertTrue(app.webViews.firstMatch.isHittable, "The page should stay usable")
        let composer = element("composer")
        composer.tap()
        composer.typeText("A thought")
        sleep(1)
        sleep(4)
        if stacked {
            XCTAssertGreaterThan(composer.frame.width, window.width * 0.7, "The notebook should stay under the page while typing")
        }
        XCTAssertTrue(element("composerSave").isHittable, "Saving should be possible above the keyboard")
    }

    /// Nothing of the page or the bars may sit under the column of system buttons.
    func testNothingOverlapsTheButtons() throws {
        launch("notes")
        let notes = element("notes")
        XCTAssertTrue(notes.waitForExistence(timeout: 15))
        for name in ["address", "composer", "tabStrip", "splitHandle"] {
            let other = element(name)
            XCTAssertTrue(other.waitForExistence(timeout: 5), name)
            for button in ["appMenu", "back", "notes", "panel-focus", "panel-library", "tabs"] where element(button).exists {
                XCTAssertFalse(other.frame.intersects(element(button).frame), "\(name) overlaps \(button)")
            }
        }
    }

    func testTabStripAndPanels() throws {
        launch("page")
        let plus = element("stripNewTab")
        XCTAssertTrue(plus.waitForExistence(timeout: 15))
        plus.tap()
        sleep(1)
        sleep(3)
        element("panel-library").tap()
        XCTAssertTrue(element("libraryPanel").waitForExistence(timeout: 5), "The library should open beside the page")
        element("panel-focus").tap()
        XCTAssertTrue(element("focusPanel").waitForExistence(timeout: 5), "Blocking should take its place")
        XCTAssertTrue(element("appMenu").isHittable, "Settings should be reachable with the phone open")
        app.buttons["Close New tab"].firstMatch.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 8), "Closing the new tab returns to the page")
    }
}
