import UIKit
import XCTest

/// For an iPhone Duo that is open. CI opens the simulator first (.github/workflows/duo.yml).
final class OpenPhoneTests: XCTestCase {
    private var app: XCUIApplication!
    private var pose: String { ProcessInfo.processInfo.environment["POSE"] ?? "any" }

    private func launch(_ screen: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-screen", screen]
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func save(_ name: String) {
        let folder = URL(fileURLWithPath: "/tmp/foldmark-shots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("open-\(pose)-\(name).png"))
    }

    /// Dark pixels in the middle of a view, on a light background: is there text to see?
    private func ink(_ element: XCUIElement) -> Int {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixels.filter { $0 < 90 }.count
    }

    func testTypedTextIsVisible() throws {
        launch("start")
        let address = element("address")
        XCTAssertTrue(address.waitForExistence(timeout: 15))
        address.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        let empty = ink(address)
        address.typeText("library hours")
        sleep(1)
        save("typing")
        XCTAssertEqual(address.value as? String, "library hours")
        let typed = ink(address)
        XCTAssertGreaterThan(typed, empty + 150, "Typed text should be visible in the address bar")
    }
}
