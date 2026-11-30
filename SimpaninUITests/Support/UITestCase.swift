//
//  UITestCase.swift
//  SimpaninUITests
//
//  Created by Inez Amanda on 18/10/26.
//
//  This Source Code Form is subject to the terms of the Mozilla Public
//  License, v. 2.0. If a copy of the MPL was not distributed with this
//  file, You can obtain one at https://mozilla.org/MPL/2.0/.
//

import XCTest

/// The main flows, on a fresh throwaway vault with an in-memory key, never a real vault.
/// Each screen is saved as a screenshot, for the design work.
/// Holds no tests: XCTest would run them again in every subclass.
class UITestCase: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SimpaninUITest"] + arguments
        app.launch()
        return app
    }

    @MainActor
    func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The same screen in Dark Mode, put back to light whatever happens, so later tests aren't affected.
    @MainActor
    func darkScreenshot(_ name: String) {
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        let light = XCUIScreen.main.screenshot().pngRepresentation
        XCUIDevice.shared.appearance = .dark
        // The app redraws a moment later. Checked rather than guessed: the screen has to change, 3 s at most.
        let deadline = Date().addingTimeInterval(3)
        while XCUIScreen.main.screenshot().pngRepresentation == light, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        screenshot(name)
    }

    /// The page viewer's page on screen, not one beside it.
    @MainActor
    func viewerShows(_ app: XCUIApplication, _ page: Int, of count: Int) -> Bool {
        let label = NSPredicate(format: "label == %@", "Halaman \(page) dari \(count)")
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if app.descendants(matching: .any).matching(label).allElementsBoundByIndex.contains(where: {
                abs($0.frame.minX) < 1 && $0.frame.width >= app.frame.width - 1
            }) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    /// Swipes the container until the element can be tapped, so a test doesn't depend on how far one swipe goes.
    /// A list or form builds its lower rows only once they're scrolled to, so the element may not exist yet.
    @MainActor
    @discardableResult
    func scroll(
        _ container: XCUIElement, to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) -> XCUIElement {
        for _ in 0..<6 where !element.isHittable { container.swipeUp() }
        XCTAssertTrue(element.isHittable, "Not reached after 6 swipes: \(element)", file: file, line: line)
        return element
    }

    /// Kunci otomatis "Segera", so leaving the app and coming back locks the vault, then back to the list.
    @MainActor
    func lockImmediately(_ app: XCUIApplication) {
        app.buttons["list.settings"].tap()
        let row = app.buttons["settings.autoLock"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["autoLock.immediately"].tap()
        app.navigationBars["Kunci otomatis"].buttons.element(boundBy: 0).tap()
        app.navigationBars["Pengaturan"].buttons.element(boundBy: 0).tap()
    }

    @MainActor
    func rows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "document.row")
    }
}
