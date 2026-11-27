import XCTest

/// This target exists only in the separate macOS-generated simulator project.
final class VisualInventoryTests: XCTestCase {
    struct Inventory: Decodable { let cases: [ScreenCase]; let viewportLimit: Int }
    struct ScreenCase: Decodable { let id: String; let screen: String; let fixture: String }
    struct Profile: Codable {
        let device: String; let appearance: String; let text: String
        let contrast: String; let transparency: String
    }

    override func setUpWithError() throws { continueAfterFailure = true }

    @MainActor
    func testInventory() throws {
        XCUIDevice.shared.orientation = .portrait
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "QualityInventory", withExtension: "json"))
        let inventory = try JSONDecoder().decode(Inventory.self, from: Data(contentsOf: url))
        let environment = ProcessInfo.processInfo.environment
        let profileJSON = try XCTUnwrap(environment["QUALITY_PROFILE_JSON"], "Run with scripts/quality/run_simulator.py so matrix settings are explicit.")
        let profile = try JSONDecoder().decode(Profile.self, from: Data(profileJSON.utf8))
        let requested = Set((environment["QUALITY_CASE_IDS"] ?? "").split(separator: ",").map(String.init))
        XCTAssertFalse(requested.isEmpty, "An empty selection must not silently pass.")
        let cases = inventory.cases.filter { requested.contains($0.id) }
        XCTAssertEqual(cases.count, requested.count, "Unknown screen case in runner configuration.")
        for item in cases {
            XCTContext.runActivity(named: item.id) { _ in
                let app = XCUIApplication(bundleIdentifier: "com.myworkout.traininglog.quality")
                app.launchEnvironment = ["TZ": "UTC"]
                app.launchArguments = ["--quality-fixture", item.fixture, "--quality-screen", item.screen,
                    "--quality-appearance", profile.appearance, "--quality-text", profile.text,
                    "--quality-contrast", profile.contrast, "--quality-transparency", profile.transparency]
                app.launch()
                XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 30), "QA app did not present a window.")
                // Startup checks UIKit's actual contrast/transparency flags. Unsupported setting automation fails.
                XCTAssertFalse(app.alerts["Couldn’t complete action"].exists, "Route or fixture prerequisites failed. The screenshot is failure evidence, not verified screen coverage.")
                performJourney(item.screen, app: app)
                var previous: Data?
                for page in 0..<inventory.viewportLimit {
                    let screenshot = app.screenshot()
                    if screenshot.pngRepresentation == previous { break }
                    previous = screenshot.pngRepresentation
                    let attachment = XCTAttachment(screenshot: screenshot)
                    attachment.name = "\(item.id)-viewport-\(page)"
                    attachment.lifetime = .keepAlways; add(attachment)
                    let tree = XCTAttachment(string: app.debugDescription)
                    tree.name = "\(item.id)-viewport-\(page)-accessibility-tree"; tree.lifetime = .keepAlways; add(tree)
                    do { try app.performAccessibilityAudit() }
                    catch { XCTFail("Accessibility audit failed for \(item.id), viewport \(page): \(error)") }
                    let scroll: XCUIElement
                    if app.scrollViews.firstMatch.exists { scroll = app.scrollViews.firstMatch }
                    else if app.tables.firstMatch.exists { scroll = app.tables.firstMatch }
                    else if app.collectionViews.firstMatch.exists { scroll = app.collectionViews.firstMatch }
                    else { break }
                    scroll.swipeUp()
                }
                app.terminate()
            }
        }
    }

    @MainActor
    private func tap(_ label: String, app: XCUIApplication) -> Bool {
        let button = app.buttons[label].firstMatch
        guard button.waitForExistence(timeout: 10) else { XCTFail("Missing control: \(label)"); return false }
        button.tap(); return true
    }

    @MainActor
    private func performJourney(_ name: String, app: XCUIApplication) {
        switch name {
        case "coachConsent":
            let multiline = app.textViews["Message to Coach"].firstMatch
            let field = multiline.exists ? multiline : app.textFields["Message to Coach"].firstMatch
            guard field.waitForExistence(timeout: 10) else { XCTFail("Missing Coach composer."); return }
            field.tap(); field.typeText("Explain this synthetic training plan.")
            _ = tap("Send message", app: app)
            XCTAssertTrue(app.buttons["Allow"].waitForExistence(timeout: 10), "Provider consent did not open.")
        case "coachActionReview":
            _ = tap("Save entry", app: app)
            XCTAssertTrue(app.navigationBars["Review action"].waitForExistence(timeout: 10))
        case "providerNew": _ = tap("Add AI provider", app: app)
        case "equipmentEditor":
            if tap("Options for Home", app: app) { _ = tap("Edit Profile", app: app) }
        case "libraryEditor": _ = tap("Add Exercise", app: app)
        case "nutrientEditor":
            let row = app.cells.containing(.staticText, identifier: "Calcium").firstMatch
            guard row.waitForExistence(timeout: 10) else { XCTFail("Missing custom nutrient row."); return }
            row.tap()
        case "historicalExercise", "historicalSet", "historicalSetAdd":
            let row = app.cells.containing(.staticText, identifier: "Barbell Bench Press").firstMatch
            guard row.waitForExistence(timeout: 10) else { XCTFail("Missing historical exercise."); return }
            row.tap()
            if name == "historicalSetAdd" { _ = tap("Add Set", app: app) }
            if name == "historicalSet" {
                guard let set = app.cells.allElementsBoundByIndex.first(where: { $0.label.contains("reps") && $0.label.contains("kg") }) else { XCTFail("Missing historical set."); return }
                set.tap()
            }
        case "historicalExerciseAdd": _ = tap("Add Exercise", app: app)
        default: break
        }
    }
}
