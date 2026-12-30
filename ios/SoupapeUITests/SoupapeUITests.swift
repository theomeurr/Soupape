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
        for (id, label, name) in [("mileage", "Kilométrage", "1-kilometrage"), ("fuel", "Essence", "2-essence"), ("service", "Entretien", "3-entretien"), ("insurance", "Assurance", "4-assurance"), ("expenses", "Frais", "4-frais")] {
            launch(id)
            XCTAssertTrue(app.navigationBars[label].waitForExistence(timeout: 5))
            shot(name)
            app.swipeUp()
            shot(name + "-bas")
        }
    }

    func testSwitchesTabs() {
        launch("mileage")
        for label in ["Essence", "Entretien", "Assurance", "Frais", "Kilométrage"] {
            app.tabBars.buttons[label].tap()
            XCTAssertTrue(app.navigationBars[label].waitForExistence(timeout: 5))
        }
    }

    func testAddFillComputesTotal() {
        launch("fuel")
        app.buttons["quickFill"].tap()
        let liters = app.textFields["Litres"]
        XCTAssertTrue(liters.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["save"].isEnabled)
        liters.tap(); liters.typeText("4000")
        XCTAssertEqual(liters.value as? String, "40,00")
        app.textFields["Prix au litre"].tap(); app.textFields["Prix au litre"].typeText("19")
        XCTAssertEqual(app.textFields["Prix au litre"].value as? String, "1,9")
        XCTAssertEqual(app.textFields["Montant"].value as? String, "76,00")
        shot("5-plein")
        app.buttons["save"].tap()
        app.swipeUp()
        XCTAssertTrue(row("76,00").waitForExistence(timeout: 5))
    }

    func testFillOdometerAppearsInMileage() {
        launch("mileage")
        app.buttons["quickFill"].tap()
        let liters = app.textFields["Litres"]
        XCTAssertTrue(liters.waitForExistence(timeout: 5))
        liters.tap(); liters.typeText("4000")
        app.textFields["Prix au litre"].tap(); app.textFields["Prix au litre"].typeText("1900")
        app.swipeUp()
        app.textFields["Compteur"].tap(); app.textFields["Compteur"].typeText("48912")
        app.buttons["save"].tap()
        app.swipeUp()
        let added = app.buttons.matching(NSPredicate(format: "label CONTAINS '912 km' AND label CONTAINS 'Plein'")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        shot("17-releves")
        added.tap()
        XCTAssertTrue(app.navigationBars["Plein"].waitForExistence(timeout: 5))
    }

    func testAddExpense() {
        launch("expenses")
        app.buttons["add"].tap()
        let amount = app.textFields["Montant"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("780")
        shot("18-depense")
        app.buttons["save"].tap()
        app.swipeUp()
        XCTAssertTrue(row("7,80").waitForExistence(timeout: 5))
    }

    func testWorkTripFeedsAllowance() {
        launch("mileage")
        let trips = app.buttons["trips"]
        XCTAssertTrue(trips.waitForExistence(timeout: 5))
        if !trips.isHittable { app.swipeUp() }
        trips.tap()
        app.buttons["addTrip"].tap()
        let km = app.textFields["Distance de l'aller"]
        XCTAssertTrue(km.waitForExistence(timeout: 5))
        km.tap(); km.typeText("50")
        app.textFields["Motif"].tap(); app.textFields["Motif"].typeText("Chantier")
        shot("19-trajet")
        app.buttons["save"].tap()
        XCTAssertTrue(row("Chantier").waitForExistence(timeout: 5))
        shot("20-trajets")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row("cette année").waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Barème'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Barème kilométrique"].waitForExistence(timeout: 5))
        shot("21-bareme")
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
        shot("8-choix")
        app.buttons["Rappel"].tap()
        XCTAssertTrue(app.navigationBars["Nouveau rappel"].waitForExistence(timeout: 5))
        app.textFields["Intitulé"].tap(); app.textFields["Intitulé"].typeText("Courroie")
        shot("8-rappel")
        app.buttons["save"].tap()
        app.swipeUp()
        XCTAssertTrue(row("Courroie").waitForExistence(timeout: 5))
    }

    func testAutoInsurance() {
        launch("insurance")
        let auto = app.buttons["autoInsurance"]
        XCTAssertTrue(auto.waitForExistence(timeout: 5))
        auto.tap()
        XCTAssertTrue(app.navigationBars["Cotisation automatique"].waitForExistence(timeout: 5))
        shot("15-cotisation-auto")
        app.buttons["save"].tap()
        XCTAssertTrue(row("prochaine le").waitForExistence(timeout: 5))
        shot("16-assurance-auto")
    }

    func testStations() {
        launch("fuel")
        app.buttons["stations"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        let found = row("Le moins cher").waitForExistence(timeout: 45)
        shot("9-stations")
        // Le service officiel peut être injoignable : il faut alors un message clair, jamais un chargement sans fin.
        XCTAssertTrue(found || row("Stations indisponibles").exists)
        print("STATIONS EN DIRECT : \(found ? "oui" : "non")")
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
