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

        let field = app.textFields["weekGoal"]
        let nextWeek = app.buttons["Next week"]
        let previousWeek = app.buttons["Previous week"]
        func scrollToEditor() {
            for _ in 0..<3 where !field.isHittable || !nextWeek.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(field.waitForExistence(timeout: 5))
        }
        scrollToEditor()

        // An empty field reports its placeholder: the default goal, or a dash.
        func removeGoal() {
            let remove = app.buttons["Remove this goal"]
            if remove.exists { remove.tap() }
        }
        func goal() -> String {
            app.buttons["Remove this goal"].exists ? field.value as? String ?? "" : ""
        }
        func replaceGoal(with text: String) {
            removeGoal()
            guard !text.isEmpty else { return }
            field.tap()
            field.typeText(text)
        }

        let firstOriginal = goal()
        nextWeek.tap()
        let secondOriginal = goal()
        previousWeek.tap()

        replaceGoal(with: "42")
        // Moving to another week saves what was typed, for the week it was typed in.
        nextWeek.tap()
        XCTAssertEqual(goal(), secondOriginal)
        replaceGoal(with: "43")
        previousWeek.tap()
        XCTAssertEqual(goal(), "42")
        // So does leaving the tab, which also returns to this week.
        nextWeek.tap()
        replaceGoal(with: "44")
        app.buttons["Done"].tap()
        // The tab bar shrinks to one button while scrolled down.
        app.swipeDown(velocity: .slow)
        app.tabBars.buttons["Races"].tap()
        goalsTab.tap()
        scrollToEditor()
        XCTAssertEqual(goal(), "42")
        nextWeek.tap()
        XCTAssertEqual(goal(), "44")

        replaceGoal(with: secondOriginal)
        previousWeek.tap()
        replaceGoal(with: firstOriginal)
        nextWeek.tap()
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
