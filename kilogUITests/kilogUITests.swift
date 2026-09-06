//
//  kilogUITests.swift
//  kilogUITests
//
//  Created by Willem van der Vorst on 08.04.26.
//

import XCTest

final class kilogUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
    }

    @MainActor
    func testGoalEditsStayIndependentAndPersistOnFocusLoss() throws {
        let app = XCUIApplication()
        app.launch()

        // A fresh simulator can show HealthKit's authorization sheet.
        addUIInterruptionMonitor(withDescription: "Health authorization") { alert in
            let allow = alert.buttons["Allow"]
            if allow.exists {
                allow.tap()
                return true
            }
            return false
        }

        let goalsTab = app.tabBars.buttons["Goals"]
        XCTAssertTrue(goalsTab.waitForExistence(timeout: 10))
        goalsTab.tap()
        XCTAssertTrue(goalsTab.wait(for: \.isSelected, toEqual: true, timeout: 5))

        let fields = app.textFields.matching(identifier: "Goal")
        let first = fields.element(boundBy: 0)
        let second = fields.element(boundBy: 1)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(second.exists)
        let firstOriginal = first.value as? String ?? ""
        let secondOriginal = second.value as? String ?? ""

        func replace(_ field: XCUIElement, with text: String) {
            field.tap()
            let value = field.value as? String ?? ""
            if value != "Goal" {
                // Right-aligned fields can place the caret before existing digits
                // on a center tap. Move to the end before deleting the old value.
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
            }
            if !text.isEmpty { field.typeText(text) }
        }

        replace(first, with: "42")
        XCTAssertEqual(second.value as? String, secondOriginal)
        replace(second, with: "43")
        XCTAssertEqual(first.value as? String, "42")
        // Focusing another field commits the second draft, just as before.
        first.tap()
        app.tabBars.buttons["Races"].tap()
        goalsTab.tap()
        XCTAssertEqual(first.value as? String, "42")
        XCTAssertEqual(second.value as? String, "43")

        replace(first, with: firstOriginal == "Goal" ? "" : firstOriginal)
        replace(second, with: secondOriginal == "Goal" ? "" : secondOriginal)
        first.tap()
        app.tabBars.buttons["Races"].tap()
    }

    @MainActor
    func testReturningFromBackgroundKeepsSelectedTabUsable() throws {
        let app = XCUIApplication()
        app.launch()
        let goals = app.tabBars.buttons["Goals"]
        XCTAssertTrue(goals.waitForExistence(timeout: 10))
        goals.tap()
        XCTAssertTrue(goals.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(goals.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.tabBars.buttons["Overview"].tap()
        XCTAssertTrue(app.tabBars.buttons["Overview"].isSelected)
        XCTAssertFalse(app.buttons["Allow"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
