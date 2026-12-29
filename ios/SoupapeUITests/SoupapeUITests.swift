import XCTest

final class SoupapeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ tab: String, demo: Bool = true, extra: [String] = []) {
        app.launchArguments = (demo ? ["-demo"] : []) + ["-tab", tab] + extra
        app.launch()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 1.5)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func row(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testTabs() {
        launch("mileage")
        for (label, name) in [("Kilométrage", "1-kilometrage"), ("Essence", "2-essence"), ("Entretien", "3-entretien"), ("Assurance", "4-assurance")] {
            app.tabBars.buttons[label].tap()
            XCTAssertTrue(app.navigationBars[label].waitForExistence(timeout: 5))
            shot(name)
            app.swipeUp()
            shot(name + "-bas")
            app.swipeDown()
        }
    }

    func testAddFillComputesTotal() {
        launch("fuel")
        app.buttons["quickFill"].tap()
        let liters = app.textFields["Litres"]
        XCTAssertTrue(liters.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["save"].isEnabled)
        liters.tap(); liters.typeText("40")
        app.textFields["Prix au litre"].tap(); app.textFields["Prix au litre"].typeText("1,9")
        XCTAssertEqual(app.textFields["Montant"].value as? String, "76")
        shot("5-plein")
        app.buttons["save"].tap()
        app.swipeUp()
        XCTAssertTrue(row("76,00").waitForExistence(timeout: 5))
    }

    func testGarageAndDocuments() {
        launch("mileage")
        app.buttons["garage"].tap()
        XCTAssertTrue(app.navigationBars["Garage"].waitForExistence(timeout: 5))
        shot("6-garage")
        app.buttons["documents"].tap()
        XCTAssertTrue(app.navigationBars["Documents"].waitForExistence(timeout: 5))
        shot("7-documents")
    }

    func testReminderFlow() {
        launch("service")
        app.buttons["add"].tap()
        app.buttons["Rappel"].tap()
        XCTAssertTrue(app.navigationBars["Nouveau rappel"].waitForExistence(timeout: 5))
        app.textFields["Intitulé"].tap(); app.textFields["Intitulé"].typeText("Courroie")
        shot("8-rappel")
        app.buttons["save"].tap()
        app.swipeUp()
        XCTAssertTrue(row("Courroie").waitForExistence(timeout: 5))
    }

    func testStations() {
        launch("fuel")
        app.swipeUp(velocity: .slow)
        app.buttons["stations"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        XCTAssertTrue(row("Le moins cher").waitForExistence(timeout: 40))
        shot("9-stations")
    }

    func testEmptyAndDark() {
        launch("mileage", demo: false)
        shot("10-vide-km")
        app.tabBars.buttons["Essence"].tap(); shot("11-vide-essence")
        app.tabBars.buttons["Entretien"].tap(); shot("12-vide-entretien")
        launch("fuel", extra: ["-appearance", "Sombre"])
        shot("13-sombre-essence")
        app.tabBars.buttons["Entretien"].tap(); shot("14-sombre-entretien")
    }
}
