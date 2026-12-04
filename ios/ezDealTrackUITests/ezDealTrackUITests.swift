import XCTest

/// These tests never need credentials or production records. Every launch explicitly
/// selects the in-memory demo so CI can exercise native workflows safely.
final class ezDealTrackUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testDemoScreenshots() {
        let app = launchDemo()
        attachScreenshot(app, named: "01-today")

        selectTab("Deals", in: app)
        XCTAssertTrue(app.textFields["dealSearch"].waitForExistence(timeout: 10))
        attachScreenshot(app, named: "02-deals")

        selectTab("Agenda", in: app)
        XCTAssertTrue(app.scrollViews["agendaScreen"].waitForExistence(timeout: 10))
        attachScreenshot(app, named: "03-agenda")

        selectTab("Progress", in: app)
        XCTAssertTrue(app.scrollViews["progressScreen"].waitForExistence(timeout: 10))
        attachScreenshot(app, named: "04-progress")
    }

    @MainActor
    func testChecklistChangeRemainsWhenDealIsReopened() {
        let app = launchDemo()
        selectTab("Deals", in: app)
        search("M4281", in: app)
        openCustomer("Jamie Bennett", fixtureID: "demo-delivery", in: app)

        let registration = app.buttons["checklist_registration"]
        XCTAssertTrue(registration.waitForExistence(timeout: 10))
        reveal(registration, in: app)
        XCTAssertEqual(registration.label, "Registration, incomplete")
        registration.tap()
        wait(for: registration, matching: NSPredicate(format: "label == %@", "Registration, complete"))
        attachScreenshot(app, named: "05-deal-checklist")

        let navigationBar = app.navigationBars["Deal details"]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 10))
        let back = navigationBar.buttons.element(boundBy: 0)
        XCTAssertTrue(back.exists, "The native deal navigation bar must expose a Back button.")
        back.tap()
        XCTAssertTrue(app.textFields["dealSearch"].waitForExistence(timeout: 10))
        openCustomer("Jamie Bennett", fixtureID: "demo-delivery", in: app)
        wait(for: app.buttons["checklist_registration"],
             matching: NSPredicate(format: "label == %@", "Registration, complete"))
    }

    @MainActor
    func testCreateDealAndSearchEarlierMonth() {
        let app = launchDemo()
        selectTab("Deals", in: app)

        let add = app.buttons["addDealFromList"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()

        let customer = app.textFields["customerNameField"]
        let stock = app.textFields["stockNumberField"]
        XCTAssertTrue(customer.waitForExistence(timeout: 10))
        customer.tap()
        customer.typeText("Morgan Example")
        stock.tap()
        stock.typeText("UITEST001")

        let save = app.buttons["saveDealButton"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        wait(for: customer, matching: NSPredicate(format: "exists == false"))

        search("UITEST001", in: app)
        let newDeal = customerElement("Morgan Example", in: app)
        XCTAssertTrue(newDeal.waitForExistence(timeout: 10), "The new deal must be visible in the shared demo store.")

        // DemoData dates this fixture one month before today. Its stock number must
        // remain searchable even while the current month is selected in Deals.
        search("M3902", in: app)
        XCTAssertTrue(app.staticTexts["Searching every month"].waitForExistence(timeout: 10))
        let historicDeal = customerElement("Sam Ellis", fixtureID: "demo-carryover", in: app)
        XCTAssertTrue(historicDeal.waitForExistence(timeout: 10), "Stock search must include the earlier-month deal.")
        XCTAssertFalse(customerElement("Morgan Example", in: app).exists,
                       "Changing the query must remove non-matching current-month results.")
    }

    @MainActor
    func testLeavingDemoReturnsToSignIn() {
        let app = launchDemo()
        let settings = app.buttons["settingsButton"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()

        let signOut = app.buttons["signOutButton"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10))
        reveal(signOut, in: app)
        signOut.tap()

        // Exclude the settings-row identifier so this selects only the explicit
        // confirmation, whether iOS presents it as a sheet or an alert.
        let confirmation = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "Leave demo", "signOutButton")
        ).firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.tap()

        XCTAssertTrue(app.textFields["emailField"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields["passwordField"].exists)
        XCTAssertFalse(app.tabBars.buttons["Deals"].exists)
        attachScreenshot(app, named: "06-sign-in")
    }

    @MainActor
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "--uitesting", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 15), "Demo workspace failed to launch.")
        XCTAssertTrue(app.buttons["addDealButton"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func selectTab(_ title: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        wait(for: tab, matching: NSPredicate(format: "exists == true AND hittable == true"), timeout: 20)
        tab.tap()
        // The workflow can continue only once its destination is interactive.
        // A stable screen identifier also verifies which tab actually opened.
        let screenIdentifiers = [
            "Today": "todayScreen", "Deals": "dealsScreen",
            "Agenda": "agendaScreen", "Progress": "progressScreen"
        ]
        guard let identifier = screenIdentifiers[title] else {
            XCTFail("Unknown workspace tab: \(title)")
            return
        }
        XCTAssertTrue(app.scrollViews[identifier].waitForExistence(timeout: 20))
        // Scroll containers are not tap targets. XCTest can report an invalid
        // activation point even when their child controls are ready to use.
        let control: XCUIElement
        switch title {
        case "Today": control = app.buttons["addDealButton"]
        case "Deals": control = app.textFields["dealSearch"]
        case "Agenda": control = app.buttons["Choose a date"]
        case "Progress": control = app.buttons["Set goal"]
        default: return
        }
        wait(for: control,
             matching: NSPredicate(format: "exists == true AND hittable == true"), timeout: 20)
    }

    @MainActor
    private func search(_ query: String, in app: XCUIApplication) {
        let field = app.textFields["dealSearch"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let clear = app.buttons["Clear search"]
        if clear.exists {
            reveal(clear, in: app, direction: .down)
            clear.tap()
        }
        reveal(field, in: app, direction: .down)
        field.tap()
        field.typeText(query)
        wait(for: field, matching: NSPredicate(format: "value == %@", query))
    }

    @MainActor
    private func openCustomer(_ name: String, fixtureID: String, in app: XCUIApplication) {
        let row = customerElement(name, fixtureID: fixtureID, in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Expected demo customer \(name).")
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.buttons["editDealButton"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func customerElement(_ name: String, fixtureID: String? = nil, in app: XCUIApplication) -> XCUIElement {
        // SwiftUI combines a deal card's accessibility children. Its stable card
        // identifier avoids confusing keyboard suggestions with saved deal rows.
        if let fixtureID {
            return app.descendants(matching: .any).matching(identifier: "dealRow_\(fixtureID)").firstMatch
        }
        return app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "dealRow_", name)
        ).firstMatch
    }

    private enum ScrollDirection: Equatable { case up, down }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, direction: ScrollDirection = .up) {
        for _ in 0..<6 where !element.isHittable {
            let scroll = app.scrollViews.firstMatch
            if scroll.exists {
                if direction == .up { scroll.swipeUp() } else { scroll.swipeDown() }
            } else {
                if direction == .up { app.swipeUp() } else { app.swipeDown() }
            }
        }
        XCTAssertTrue(element.isHittable, "Expected control to be reachable without fixed screen coordinates.")
    }

    @MainActor
    private func wait(for element: XCUIElement, matching predicate: NSPredicate, timeout: TimeInterval = 10) {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed,
                       "Expected UI state did not settle: \(predicate.predicateFormat)")
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
