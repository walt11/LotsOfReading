import XCTest

final class ReaderUITests: XCTestCase {
    func testAppStoreScreenshots() {
        let app = XCUIApplication()
        app.launchArguments = ["--store-screenshots", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let headline = app.staticTexts["A trail worth taking your time on"]
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        capture("Store-01-Reading-list")
        headline.tap()
        XCTAssertTrue(app.webViews.staticTexts["The value of a slower morning"].waitForExistence(timeout: 15))
        capture("Store-02-Article-reader")
        app.navigationBars.buttons["Back"].tap()
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        app.buttons["Show feeds"].tap()
        XCTAssertTrue(app.buttons["All articles"].waitForExistence(timeout: 5))
        capture("Store-03-Your-library")
        app.buttons["Unread"].tap()
        if app.buttons["All articles"].isHittable { app.buttons["Show feeds"].tap() }
        app.buttons["List options"].tap(); app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["App theme"].waitForExistence(timeout: 5))
        app.buttons["App theme"].tap()
        XCTAssertTrue(app.buttons["Theme-classic"].waitForExistence(timeout: 5))
        capture("Store-04-Five-themes")
        app.buttons["Theme-midnight"].tap()
        app.navigationBars.buttons["Back"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        capture("Store-05-Dark-reading")
        app.buttons["List options"].tap(); app.buttons["Settings"].tap()
        app.buttons["App theme"].tap(); app.buttons["Theme-classic"].tap()
        app.navigationBars.buttons["Back"].tap()
        app.buttons["Accent color"].tap()
        XCTAssertTrue(app.buttons["Purple accent"].waitForExistence(timeout: 5))
        app.buttons["Purple accent"].tap()
        capture("Store-06-Your-accent")
    }

    func testLocalAccountOnboardingAndLibrarySettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--local-onboarding-test", "-appTheme", "classic", "-refreshOnOpening", "NO", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        XCTAssertTrue(app.buttons["Start reading"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["Username"].exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        capture("Local account welcome")
        app.buttons["Start reading"].tap()
        XCTAssertTrue(app.staticTexts["Your reading starts here"].waitForExistence(timeout: 5))
        capture("Local library first run")
        app.buttons["Add a feed"].tap()
        XCTAssertTrue(app.textFields["Feed or website URL"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        app.buttons["Import OPML"].tap()
        XCTAssertTrue(app.buttons["Import subscriptions (OPML)"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Import subscriptions (OPML)"].isEnabled)
        XCTAssertTrue(app.buttons["Export subscriptions (OPML)"].isEnabled)
        app.buttons["Manage folders"].tap()
        app.textFields["Folder name"].tap(); app.textFields["Folder name"].typeText("Daily reads")
        app.buttons["Create folder"].tap()
        XCTAssertTrue(app.buttons["Daily reads"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        app.buttons["List options"].tap(); app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["On this device"].waitForExistence(timeout: 5))
        capture("Local account settings")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'On this device'")).firstMatch.tap()
        app.buttons["Add account"].tap()
        app.buttons["Account type, On this device"].tap()
        app.buttons["FreshRSS"].tap()
        XCTAssertTrue(app.textFields["Username"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields.firstMatch.exists)
    }
    func testLocalFeedSubscriptionReadingAndUndo() {
        let app = XCUIApplication()
        app.launchArguments = ["--local-onboarding-test", "--local-feed-fixtures", "-appTheme", "classic", "-markReadOnOpen", "YES", "-refreshOnOpening", "NO", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        app.buttons["Start reading"].tap()
        XCTAssertTrue(app.buttons["Add a feed"].waitForExistence(timeout: 5))
        app.buttons["Add a feed"].tap()
        let address = app.textFields["Feed or website URL"]
        address.tap(); address.typeText("https://feeds.example.test/rss")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["A quiet morning, a good story"].waitForExistence(timeout: 10))
        capture("Local subscribed articles")
        app.staticTexts["A quiet morning, a good story"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Your reading, on your terms"].waitForExistence(timeout: 10))
        capture("Local article reader")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertFalse(app.staticTexts["A quiet morning, a good story"].exists)
        app.buttons["Mark all displayed articles as read"].tap()
        XCTAssertTrue(app.staticTexts["All caught up"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["Make room for what interests you"].exists)
        app.buttons["List options"].tap(); app.buttons["Refresh now"].tap()
        XCTAssertTrue(app.staticTexts["Make room for what interests you"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["A quiet morning, a good story"].exists)
    }
    func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--demo", "-markReadOnOpen", "YES", "-unreadOnly", "NO"] + extra
        app.launch()
        XCTAssertTrue(app.navigationBars["Unread"].waitForExistence(timeout: 10))
        return app
    }
    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testReaderStaysOpenAfterAutomaticReadAndCanMarkUnread() {
        let app = launch()
        app.staticTexts["Your news. Your cloud. Your pace."].tap()
        XCTAssertTrue(app.buttons["Mark unread"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars.buttons["Article options"].isHittable)
        XCTAssertTrue(app.webViews.staticTexts["A home for every feed"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.webViews.firstMatch.frame.maxY, app.windows.firstMatch.frame.maxY, accuracy: 1)
        XCTAssertTrue(app.webViews.firstMatch.frame.contains(app.buttons["Next article"].frame))
        app.buttons["Mark unread"].tap()
        XCTAssertTrue(app.buttons["Mark read"].exists)
        capture("Reader")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(waitForOrientation(app, landscape: true))
        XCTAssertTrue(app.navigationBars.buttons["Article options"].isHittable)
        XCTAssertTrue(app.buttons["Mark read"].exists)
        let web = app.webViews.firstMatch
        let finalParagraph = web.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Read and starred changes'")).firstMatch
        XCTAssertTrue(finalParagraph.exists)
        // Start outside the floating capsule so this gesture scrolls the article.
        for _ in 0..<3 where finalParagraph.frame.maxY > app.buttons["Next article"].frame.minY {
            web.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.65))
                .press(forDuration: 0.1, thenDragTo: web.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.15)))
        }
        XCTAssertLessThanOrEqual(finalParagraph.frame.maxY, app.buttons["Next article"].frame.minY)
        capture("Reader landscape")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(waitForOrientation(app, landscape: false))
        XCTAssertTrue(app.navigationBars.buttons["Article options"].isHittable)
        capture("Floating reader portrait")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Your news. Your cloud. Your pace."].waitForExistence(timeout: 5))
    }
    private func waitForOrientation(_ app: XCUIApplication, landscape: Bool) -> Bool {
        let predicate = NSPredicate { element, _ in
            guard let window = element as? XCUIElement else { return false }
            return landscape ? window.frame.width > window.frame.height : window.frame.height > window.frame.width
        }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: app.windows.firstMatch)], timeout: 5) == .completed
    }
    func testBulkReadUndoAndSettingsAccess() {
        let app = launch()
        app.buttons["Mark all displayed articles as read"].tap()
        XCTAssertTrue(app.staticTexts["All caught up"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["Your news. Your cloud. Your pace."].exists)
        app.buttons["List options"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["App theme"].tap()
        XCTAssertTrue(app.navigationBars["App theme"].waitForExistence(timeout: 5))
        capture("Theme picker")
    }
    func testBulkReadBannerExpiresAndCanBeDismissed() {
        var app = launch(["-appTheme", "classic"])
        app.buttons["Mark all displayed articles as read"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 2))
        capture("Temporary undo banner")
        let expired = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["Undo"])
        XCTAssertEqual(XCTWaiter.wait(for: [expired], timeout: 10), .completed)
        XCTAssertFalse(app.buttons["Dismiss read notification"].exists)
        XCTAssertTrue(app.staticTexts["All caught up"].exists)
        capture("Undo banner dismissed automatically")

        app.terminate()
        app = launch(["-appTheme", "classic"])
        app.buttons["Mark all displayed articles as read"].tap()
        app.buttons["Dismiss read notification"].tap()
        XCTAssertFalse(app.buttons["Undo"].exists)
        XCTAssertTrue(app.staticTexts["All caught up"].exists)
    }
    func testSearchIconAndBottomMenu() {
        let app = launch(["-appTheme", "classic"])
        let field = app.textFields["Search downloaded articles"]
        XCTAssertFalse(field.exists)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        let search = app.navigationBars.buttons["Search articles"]
        XCTAssertTrue(search.exists)
        let menu = app.buttons["List options"]
        XCTAssertGreaterThan(menu.frame.midY, app.windows.firstMatch.frame.height * 0.75)
        XCTAssertGreaterThan(menu.frame.midX, app.windows.firstMatch.frame.width * 0.5)
        let markRead = app.buttons["Mark all displayed articles as read"]
        XCTAssertFalse(app.navigationBars.buttons["Mark all displayed articles as read"].exists)
        XCTAssertGreaterThan(markRead.frame.midX, app.windows.firstMatch.frame.width * 0.5)
        XCTAssertEqual(markRead.frame.midY, menu.frame.midY, accuracy: 2)
        XCTAssertLessThan(markRead.frame.midX, menu.frame.midX)
        let list = app.collectionViews["Article list"]
        XCTAssertTrue(list.exists)
        XCTAssertEqual(list.frame.maxY, app.windows.firstMatch.frame.maxY, accuracy: 1)
        XCTAssertTrue(list.frame.contains(menu.frame))
        capture("Updated article toolbar")
        search.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("cloud")
        XCTAssertTrue(app.staticTexts["Your news. Your cloud. Your pace."].exists)
        let filteredOut = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["A little less scrolling, a little more reading"])
        XCTAssertEqual(XCTWaiter.wait(for: [filteredOut], timeout: 5), .completed)
        capture("Search articles")
        app.buttons["Clear search"].tap()
        field.typeText("no matching headline")
        XCTAssertTrue(app.staticTexts["No matching articles"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertFalse(field.exists)
        XCTAssertTrue(app.staticTexts["A little less scrolling, a little more reading"].exists)
        menu.tap()
        app.buttons["Mark these articles read"].tap()
        XCTAssertTrue(app.staticTexts["All caught up"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["Your news. Your cloud. Your pace."].exists)
    }
    func testExpandedSettingsAndOPML() {
        let app = launch(["-appTheme", "classic"])
        app.buttons["List options"].tap(); app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        capture("Settings overview")
        app.buttons["Subscriptions & OPML"].tap()
        XCTAssertTrue(app.buttons["Import subscriptions (OPML)"].exists)
        XCTAssertTrue(app.buttons["Export subscriptions (OPML)"].exists)
        capture("Import and export subscriptions")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Sync & offline"].tap()
        XCTAssertTrue(app.switches["Background refresh"].exists)
        XCTAssertTrue(app.switches["Wi-Fi only downloads"].exists)
        capture("Offline settings")
    }
    func testReaderNavigationAndTags() {
        let app = launch(["-appTheme", "classic", "-accentColorHex", "#AF52DE"])
        app.staticTexts["Your news. Your cloud. Your pace."].tap()
        let next = app.buttons["Next article"]
        XCTAssertTrue(next.waitForExistence(timeout: 5)); XCTAssertTrue(next.isEnabled)
        app.buttons["Save for later"].tap()
        XCTAssertTrue(app.buttons["Remove from read later"].exists)
        let menu = app.navigationBars.buttons["Article options"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "Article options").count, 1)
        XCTAssertLessThan(menu.frame.midY, app.windows.firstMatch.frame.height * 0.25)
        XCTAssertGreaterThan(menu.frame.midX, app.windows.firstMatch.frame.width * 0.5)
        XCTAssertFalse(app.buttons["Read aloud"].exists)
        capture("Reader toolbar")
        menu.tap()
        XCTAssertFalse(app.buttons["Highlights & notes"].exists)
        XCTAssertFalse(app.buttons["Listen to episode"].exists)
        capture("Article menu")
        app.buttons["Tags"].tap()
        let tags = app.textFields["Comma-separated tags"]
        XCTAssertTrue(tags.waitForExistence(timeout: 5)); tags.tap(); tags.typeText("Research, News")
        app.buttons["Save tags"].tap()
        app.buttons["Article options"].tap(); app.buttons["Tags"].tap()
        XCTAssertTrue(tags.waitForExistence(timeout: 5))
        XCTAssertEqual(tags.value as? String, "News, Research")
        capture("Article tags")
        app.buttons["Cancel"].tap()
        next.tap()
        XCTAssertTrue(app.navigationBars["Technology"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Previous article"].isEnabled)
        XCTAssertFalse(app.buttons["Next article"].isEnabled)
        app.buttons["Previous article"].tap()
        XCTAssertTrue(app.navigationBars["Nextcloud Blog"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.webViews.staticTexts["A home for every feed"].waitForExistence(timeout: 15))
        capture("Reader navigation")
    }
    func testAccentNavigationAndBackGesture() {
        let app = launch(["-appTheme", "classic", "-accentColorHex", "#AF52DE"])
        capture("Accent list navigation")
        app.navigationBars["Unread"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        capture("Accent feed navigation")
        app.buttons["All articles"].tap()
        XCTAssertTrue(app.navigationBars["All articles"].waitForExistence(timeout: 5))
        // Swipe back starts at the screen edge, rather than the iPad split-view divider.
        if app.buttons["Settings"].exists {
            app.navigationBars["All articles"].buttons["Show feeds"].tap()
            XCTAssertFalse(app.buttons["Settings"].exists)
        }
        app.staticTexts["Your news. Your cloud. Your pace."].tap()
        XCTAssertTrue(app.navigationBars["Nextcloud Blog"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.webViews.staticTexts["A home for every feed"].waitForExistence(timeout: 15))
        capture("Accent article navigation")
        app.navigationBars["Nextcloud Blog"].buttons["Back"].tap()
        XCTAssertTrue(app.navigationBars["All articles"].waitForExistence(timeout: 5))
        app.staticTexts["Your news. Your cloud. Your pace."].tap()
        XCTAssertTrue(app.navigationBars["Nextcloud Blog"].waitForExistence(timeout: 5))
        let reader = app.webViews.firstMatch
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.002, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: reader.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        if app.windows.firstMatch.frame.width >= 600 {
            // iPad reserves the screen edge for revealing the feed sidebar.
            XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        } else {
            XCTAssertTrue(app.navigationBars["All articles"].waitForExistence(timeout: 5))
        }
    }
    func testSavedSearchAndSelectiveBulkRead() {
        let app = launch(["-appTheme", "classic"])
        app.buttons["List options"].tap(); app.buttons["Save this search"].tap()
        XCTAssertTrue(app.navigationBars["Saved search"].waitForExistence(timeout: 5))
        capture("Saved search editor")
        app.buttons["Cancel"].tap()
        app.buttons["List options"].tap(); app.buttons["Select articles"].tap()
        app.staticTexts["Your news. Your cloud. Your pace."].tap()
        capture("Floating selection controls")
        app.buttons["Read (1)"].tap()
        XCTAssertFalse(app.staticTexts["Your news. Your cloud. Your pace."].exists)
        XCTAssertTrue(app.staticTexts["A little less scrolling, a little more reading"].exists)
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["Your news. Your cloud. Your pace."].exists)
    }
    func testLiveThemeChangesAndAccentColorPersistence() {
        // Use real stored settings so changes can propagate and survive a relaunch.
        var app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"])
        app.buttons["List options"].tap(); app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        for theme in ["classic", "midnight", "classic"] {
            app.buttons["App theme"].tap()
            let choice = app.buttons["Theme-" + theme]
            XCTAssertTrue(choice.waitForExistence(timeout: 5)); choice.tap()
            XCTAssertTrue(choice.isSelected)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.buttons["Accent color"].waitForExistence(timeout: 5))
            capture("Live settings theme-" + theme)
        }
        app.buttons["Accent color"].tap()
        let purple = app.buttons["Purple accent"]
        XCTAssertTrue(purple.waitForExistence(timeout: 5)); purple.tap()
        XCTAssertTrue(purple.isSelected)
        capture("Accent color settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Purple"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        capture("Custom accent article list")
        app.staticTexts["Your news. Your cloud. Your pace."].tap()
        XCTAssertTrue(app.buttons["Article options"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.webViews.staticTexts["A home for every feed"].waitForExistence(timeout: 15))
        capture("Custom accent reader")
        app.terminate()
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"])
        app.buttons["List options"].tap(); app.buttons["Settings"].tap()
        app.buttons["Accent color"].tap()
        XCTAssertTrue(app.buttons["Purple accent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Purple accent"].isSelected)
        app.buttons["Custom accent color"].coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Grid"].waitForExistence(timeout: 5))
        capture("Full accent color picker")
        app.cells["black 0"].tap()
        if app.buttons["close"].exists { app.buttons["close"].tap() }
        else { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.7)).tap() }
        XCTAssertTrue(app.buttons["Reset to blue"].waitForExistence(timeout: 5))
        capture("Custom color selected")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Custom"].waitForExistence(timeout: 5))
        app.buttons["Accent color"].tap()
        app.buttons["Reset to blue"].tap()
        XCTAssertTrue(app.buttons["Blue accent"].isSelected)
    }
    func testAllThemesAndLargeText() {
        for theme in ["classic", "midnight", "magazine", "utility", "editorial"] {
            let app = launch(["-appTheme", theme])
            XCTAssertTrue(app.buttons["List options"].exists)
            capture("Theme-" + theme)
            app.terminate()
        }
        _ = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        capture("Accessibility text size")
    }
    func testAllListLayouts() {
        for layout in ["compact", "compactThumbnail", "detailed", "detailedThumbnail", "cards"] {
            let app = launch(["-articleLayout", layout])
            XCTAssertTrue(app.staticTexts["Your news. Your cloud. Your pace."].exists)
            capture("Layout-" + layout)
            app.terminate()
        }
    }
}
