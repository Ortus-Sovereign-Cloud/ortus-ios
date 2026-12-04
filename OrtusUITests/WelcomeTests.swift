import CryptoKit
import OrtusE2E
import XCTest

/// The phone steps against a real Ortus (started by CI, which passes its
/// address and an invitation code as ORTUS_SERVER and ORTUS_CODE).
final class WelcomeTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The step's values from CI; in CI their absence fails (not a skip).
    private func need(_ names: String...) throws {
        let env = ProcessInfo.processInfo.environment
        guard names.allSatisfy({ !(env[$0] ?? "").isEmpty }) else {
            if env["CI"] == "true" { XCTFail("\(names) are not set"); throw XCTSkip("failed") }
            throw XCTSkip("no Ortus to talk to")
        }
    }

    private func app(_ language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-reset", "-AppleLanguages", "(\(language))", "-AppleLocale", language]
        for key in ["ORTUS_SERVER", "ORTUS_CODE"] {
            if let value = ProcessInfo.processInfo.environment[key] { app.launchEnvironment[key] = value }
        }
        return app
    }

    /// S3.2: she installs the app, it takes the code from her welcome
    /// letter, and the phone becomes her key (she then signs in with it).
    func testThePhoneBecomesTheKey() throws {
        try need("ORTUS_SERVER", "ORTUS_CODE")
        let app = app()
        app.launch()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["welcome"].waitForExistence(timeout: 20))
        attach(app, "s3.2-welcome")
        app.buttons["makeKey"].tap()
        XCTAssertTrue(app.buttons["tab-more"].waitForExistence(timeout: 20), app.staticTexts["error"].exists ? app.staticTexts["error"].label : "no tab bar")
        app.buttons["tab-more"].tap()
        XCTAssertTrue(app.staticTexts["iryna@ministry.example"].waitForExistence(timeout: 10))

        // U6: the bell at the top counts what is unread (the flood plan
        // to sign, Anna's mail).
        let bell = app.buttons["bell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 10), "the bell")
        func unread() -> Int { Int((bell.value as? String) ?? "") ?? 0 }
        for _ in 0..<80 where unread() == 0 { usleep(250_000) }
        XCTAssertGreaterThan(unread(), 0, "a number on the bell")
        attach(app, "u6-bell")
        // Search from the top bar, full screen; a result opens what it found.
        app.buttons["search"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let words = app.textFields["searchField"]
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the search field")
        words.tap()
        words.typeText("gauge\n")
        let hit = app.descendants(matching: .any)["hit-mail"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 20), "a mail result; screen:\n\(app.debugDescription)")
        attach(app, "u6-search")
        // The kind chips: People has no mail; Mail has it again.
        XCTAssertTrue(app.buttons["kind-all"].isSelected)
        app.buttons["kind-people"].tap()
        XCTAssertTrue(app.buttons["kind-people"].isSelected)
        XCTAssertFalse(hit.waitForExistence(timeout: 2), "mail under People")
        app.buttons["kind-mail"].tap()
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "mail under Mail")
        attach(app, "u6-search-mail")
        hit.tap()
        XCTAssertTrue(app.textFields["reply"].waitForExistence(timeout: 10), "the thread opened")
        XCTAssertTrue(app.staticTexts["Anna Kowalska"].exists)
        attach(app, "u6-search-thread")
        back(app)
        // The words cleared: the recent searches, kept on the phone.
        let clear = app.buttons["Clear"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "back in search")
        if clear.waitForExistence(timeout: 5) { clear.tap() }
        let recent = app.buttons.matching(NSPredicate(format: "identifier == 'recentSearch' AND label == 'gauge'")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 10), "gauge among the recent searches; screen:\n\(app.debugDescription)")
        attach(app, "u6-search-recent")
        let close = app.buttons["closeSheet"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "Cancel; screen:\n\(app.debugDescription)")
        close.tap()
        // The bell opens the notifications; once read, its number goes.
        bell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Flood response plan'")).firstMatch.waitForExistence(timeout: 20), "the approval's notification")
        attach(app, "u6-notifications")
        app.buttons["closeSheet"].tap()
        for _ in 0..<80 where unread() > 0 { usleep(250_000) }
        XCTAssertEqual(0, unread(), "the bell still counts after reading")
        // The floating tab bar: Mail, Chat, Calls, Calendar, More; Drive
        // (named as on the web, not Files) is under More.
        for tab in ["tab-mail", "tab-chat", "tab-calls", "tab-calendar", "tab-more"] {
            XCTAssertTrue(app.buttons[tab].exists, "\(tab); screen:\n\(app.debugDescription)")
        }
        XCTAssertFalse(app.buttons["tab-drive"].exists, "a Drive tab")
        XCTAssertTrue(app.buttons["tab-more"].isSelected, "More is the open tab")
        tap(app, "drive")
        XCTAssertTrue(app.navigationBars["Drive"].waitForExistence(timeout: 10), "the Drive section")
        attach(app, "u6-drive")
        back(app)
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 10), "back in More")

        // The Mail tab opens on Needs you: the flood plan Taras sent her to sign.
        app.buttons["tab-mail"].tap()
        let needsYou = app.buttons["needsYou"]
        XCTAssertTrue(needsYou.waitForExistence(timeout: 20), "the Needs you pill")
        XCTAssertTrue(needsYou.isSelected, "Needs you first")
        let toSign = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Sign: Flood response plan 2026'")).firstMatch
        XCTAssertTrue(toSign.waitForExistence(timeout: 20), "the plan to sign; screen:\n\(app.debugDescription)")
        XCTAssertTrue(needsYou.label.hasPrefix("Needs you · "), needsYou.label)
        XCTAssertFalse(needsYou.label.hasSuffix(" 0"), "a count of none: \(needsYou.label)")
        attach(app, "needs-you")

        // Everything: her inbox, Anna's mail; the thread; a quick reply goes out.
        app.buttons["everything"].tap()
        XCTAssertTrue(app.buttons["everything"].isSelected)
        // The inbox's tabs in words, not their keys.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Important'")).firstMatch.waitForExistence(timeout: 20), "the Important tab")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'inbox.'")).firstMatch.exists, "a tab shows its key")
        let row = app.staticTexts["Gauge report and updated shelter agreement"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        attach(app, "inbox")
        row.tap()
        XCTAssertTrue(app.staticTexts["Anna Kowalska"].waitForExistence(timeout: 10))
        // Counts read as words do: never "1 messages".
        XCTAssertFalse(app.staticTexts["1 messages"].exists, "a singular count")
        let reply = app.textFields["reply"]
        reply.tap()
        reply.typeText("Thanks, will review")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["Sent."].waitForExistence(timeout: 20), app.staticTexts["note"].exists ? app.staticTexts["note"].label : "not sent")
        attach(app, "thread")

        // Her reply is in Sent, with whom it went to.
        back(app)
        // Back in the inbox (the screen slides back first).
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 10), "back in the inbox")
        let folders = app.buttons["folders"]
        XCTAssertTrue(folders.waitForExistence(timeout: 10))
        for _ in 0..<20 where !folders.isHittable { usleep(250_000) }
        // A menu in the iOS 26 navigation bar may not take an accessibility
        // tap ("cannot scroll to visible"): tap where it is on screen.
        func openFolders() { folders.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        openFolders()
        XCTAssertTrue(app.buttons["Sent"].waitForExistence(timeout: 10))
        app.buttons["Sent"].tap()
        XCTAssertTrue(app.navigationBars["Sent"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Gauge report'")).firstMatch.waitForExistence(timeout: 20), "the reply in Sent")
        attach(app, "sent")
        openFolders()
        XCTAssertTrue(app.buttons["Inbox"].waitForExistence(timeout: 10))
        app.buttons["Inbox"].tap()

        // A new message to Olena, picked from the suggestions; it is in Sent.
        let compose = app.buttons["compose"]
        XCTAssertTrue(compose.waitForExistence(timeout: 10))
        compose.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let to = app.textFields["to"]
        XCTAssertTrue(to.waitForExistence(timeout: 10))
        to.tap()
        to.typeText("olena")
        let olena = app.buttons.matching(NSPredicate(format: "label CONTAINS 'olena@ministry.example'")).firstMatch
        XCTAssertTrue(olena.waitForExistence(timeout: 10), "a suggestion for Olena")
        olena.tap()
        app.textFields["subject"].tap()
        app.textFields["subject"].typeText("Depot keys")
        app.textFields["message"].tap()
        app.textFields["message"].typeText("The keys are with the guard.")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Sent."].waitForExistence(timeout: 20), app.staticTexts["error"].exists ? app.staticTexts["error"].label : "not sent")
        attach(app, "compose-sent")

        // S1.9: she signs the flood plan on her phone, with its key.
        app.buttons["tab-more"].tap()
        tap(app, "foryou")
        XCTAssertTrue(app.staticTexts["Flood response plan 2026"].waitForExistence(timeout: 20))
        attach(app, "s1.9-approvals")
        app.buttons["decide"].tap()
        XCTAssertTrue(app.staticTexts["Signed."].waitForExistence(timeout: 20), app.staticTexts["note"].exists ? app.staticTexts["note"].label : "not signed")

        // Signing out ends the session; the phone signs her in again on its own.
        back(app)
        tap(app, "signOut")
        XCTAssertTrue(app.buttons["withPhone"].waitForExistence(timeout: 20))
        app.buttons["withPhone"].tap()
        XCTAssertTrue(app.buttons["tab-more"].waitForExistence(timeout: 20), app.staticTexts["error"].exists ? app.staticTexts["error"].label : "not back in")
    }

    /// An invitation page on the phone hands the app its link
    /// (ortus://join): the app joins with it, and the phone becomes the key.
    func testAnInvitationLinkOpensTheApp() throws {
        try need("ORTUS_SERVER", "ORTUS_LINK_CODE")
        let env = ProcessInfo.processInfo.environment
        let app = app()
        app.launchEnvironment["ORTUS_SERVER"] = ""
        app.launchEnvironment["ORTUS_CODE"] = ""
        app.launch()
        XCTAssertTrue(app.textFields["code"].waitForExistence(timeout: 20))
        var link = URLComponents()
        link.scheme = "ortus"
        link.host = "join"
        link.queryItems = [URLQueryItem(name: "server", value: env["ORTUS_SERVER"]), URLQueryItem(name: "code", value: env["ORTUS_LINK_CODE"])]
        // As a tapped link: through the system, which hands it to the app.
        XCUIDevice.shared.system.open(link.url!)
        // iOS may ask before handing an app a link of its own scheme.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Open"].waitForExistence(timeout: 5) { springboard.buttons["Open"].tap() }
        // The link names its installation; the person says yes.
        confirmLink(app)
        XCTAssertTrue(app.buttons["makeKey"].waitForExistence(timeout: 30),
                      app.staticTexts["error"].exists ? app.staticTexts["error"].label : "not joined; screen:\n\(app.debugDescription)\nsystem:\n\(springboard.debugDescription)")
    }

    /// "Sign in on your phone" from the web: the code from the owner's web
    /// session, opened as the QR code or button hands it to the app, signs
    /// the app in; the phone then becomes the owner's key.
    func testSignInOnThePhoneFromTheWeb() throws {
        try need("ORTUS_SERVER", "ORTUS_OWNER_SESSION", "ORTUS_OWNER_TOTP")
        let env = ProcessInfo.processInfo.environment
        // A phone link needs a session that proved itself in the last ten
        // minutes: CI's own is older by now (the build comes between), so
        // the owner signs in afresh, with the password and a code.
        let session = try Self.freshOwnerSession()
        var request = URLRequest(url: URL(string: env["ORTUS_SERVER"]! + "/api/v1/me/phone-link")!)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ortus", forHTTPHeaderField: "X-Requested-With")
        request.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization")
        let done = DispatchSemaphore(value: 0)
        var body = Data()
        URLSession.shared.dataTask(with: request) { data, _, _ in body = data ?? Data(); done.signal() }.resume()
        done.wait()
        struct Made: Decodable { let link: String }
        guard let link = try? JSONDecoder().decode(Made.self, from: body).link else {
            return XCTFail("no phone link: \(String(decoding: body, as: UTF8.self))")
        }
        let code = String(link.split(separator: "p=").last ?? "")

        let app = app()
        app.launchEnvironment["ORTUS_SERVER"] = ""
        app.launchEnvironment["ORTUS_CODE"] = ""
        app.launch()
        XCTAssertTrue(app.textFields["code"].waitForExistence(timeout: 20))
        var open = URLComponents()
        open.scheme = "ortus"
        open.host = "signin"
        open.queryItems = [URLQueryItem(name: "server", value: env["ORTUS_SERVER"]), URLQueryItem(name: "code", value: code)]
        XCUIDevice.shared.system.open(open.url!)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Open"].waitForExistence(timeout: 5) { springboard.buttons["Open"].tap() }
        // The link names its installation; the person says yes.
        confirmLink(app)
        XCTAssertTrue(app.buttons["makeKey"].waitForExistence(timeout: 30),
                      app.staticTexts["error"].exists ? app.staticTexts["error"].label : "not signed in; screen:\n\(app.debugDescription)")
        attach(app, "phone-link")

        // A channel (its call opens in the app), with a picture in it from
        // the owner's Drive; an event with a call in half an hour.
        let owner = env["ORTUS_OWNER_SESSION"]!
        let made = Self.api("POST", "/chat/rooms", #"{"kind":"channel","name":"phone-calls"}"#, session: owner)
        XCTAssertEqual(200, made.0, made.1)
        let roomID = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(made.1.utf8)) as? [String: Any])?["id"] as? String)
        let picture = try Self.upload(name: "site-plan.png", png: Self.onePixel, session: owner)
        let said = Self.api("POST", "/chat/rooms/\(roomID)/messages", "{\"text\":\"\",\"file\":\"\(picture)\"}", session: owner)
        XCTAssertEqual(200, said.0, said.1)
        let start = Date().addingTimeInterval(30 * 60)
        let ms = { (d: Date) in Int64(d.timeIntervalSince1970 * 1000) }
        let event = Self.api("POST", "/calendar/events", "{\"summary\":\"Readiness check\",\"start\":\(ms(start)),\"end\":\(ms(start.addingTimeInterval(1800))),\"kind\":\"meeting\",\"call\":true,\"attendees\":[]}", session: owner)
        XCTAssertEqual(200, event.0, event.1)
        app.buttons["makeKey"].tap()

        // The Mail tab: the Join banner when the installation gives the
        // event's call to the start page (an older one gives none: no banner).
        XCTAssertTrue(app.buttons["needsYou"].waitForExistence(timeout: 20), "the Mail tab")
        let today = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(Self.api("GET", "/today", session: owner).1.utf8)) as? [String: Any])
        let next = (today["next"] as? [[String: Any]])?.first
        let banner = app.descendants(matching: .any)["joinBanner"].firstMatch
        if next?["call"] is String {
            XCTAssertTrue(banner.waitForExistence(timeout: 20), "the Join banner; screen:\n\(app.debugDescription)")
            XCTAssertTrue(app.buttons["joinCall"].exists, "Join")
            attach(app, "join-banner")
        } else {
            XCTAssertFalse(banner.waitForExistence(timeout: 3), "a Join banner without a call")
        }

        // The calendar: the day as a timeline with Now; New event adds one.
        app.buttons["tab-calendar"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["nowLine"].firstMatch.waitForExistence(timeout: 20), "the Now line; screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["daySummary"].exists, "the day's summary")
        if Calendar.current.isDateInToday(start) {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Readiness check'")).firstMatch.waitForExistence(timeout: 20), "the event in the timeline")
        }
        attach(app, "calendar-day")
        app.buttons["newEvent"].tap()
        let eventTitle = app.textFields["eventTitle"]
        XCTAssertTrue(eventTitle.waitForExistence(timeout: 10), "the New event sheet")
        eventTitle.tap()
        eventTitle.typeText("Depot inventory")
        attach(app, "calendar-new")
        app.buttons["eventSave"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Depot inventory'")).firstMatch.waitForExistence(timeout: 20), app.staticTexts["eventError"].exists ? app.staticTexts["eventError"].label : "the new event; screen:\n\(app.debugDescription)")
        attach(app, "calendar-saved")

        // The room: its people in the header, the picture from Drive, the
        // day it starts, one's own message on the trailing side.
        app.buttons["tab-chat"].tap()
        let channel = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'phone-calls'")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 20), "the channel; screen:\n\(app.debugDescription)")
        channel.tap()
        XCTAssertTrue(app.staticTexts["roomPeople"].waitForExistence(timeout: 20), "how many are in the room")
        XCTAssertEqual("1 person", app.staticTexts["roomPeople"].label)
        XCTAssertFalse(app.descendants(matching: .any)["e2eLock"].firstMatch.exists, "a lock on a plain room")
        XCTAssertTrue(app.buttons["attach"].exists, "Attach")
        let image = app.descendants(matching: .any).matching(NSPredicate(format: "(identifier == 'fileImage' OR identifier == 'fileRow') AND label CONTAINS 'site-plan.png'")).firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 20), "the picture; screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.descendants(matching: .any)["fileImage"].firstMatch.waitForExistence(timeout: 20), "its thumbnail; screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["dayDivider"].exists && app.staticTexts["dayDivider"].label == "Today", "the Today divider")
        let message = app.textFields["message"]
        message.tap()
        message.typeText("On my way")
        app.buttons["sendChat"].tap()
        let mine = app.descendants(matching: .any).matching(identifier: "own").containing(NSPredicate(format: "label == 'On my way'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 20), "one's own message; screen:\n\(app.debugDescription)")
        XCTAssertGreaterThan(mine.frame.maxX, app.frame.midX, "on the trailing side")
        attach(app, "chat-room")

        let call = app.buttons["call"]
        XCTAssertTrue(call.waitForExistence(timeout: 10))
        call.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // Natively: the phone joined and the media node answered its offer.
        XCTAssertTrue(app.staticTexts["answered"].waitForExistence(timeout: 40) || app.otherElements["answered"].exists, "the media node's answer; screen:\n\(app.debugDescription)")
        XCTAssertFalse(app.staticTexts["callError"].exists)
        // The title with the time in the call and how many are in it.
        XCTAssertEqual("phone-calls", app.staticTexts["callTitle"].label.replacingOccurrences(of: "# ", with: ""))
        XCTAssertTrue(app.staticTexts["callElapsed"].waitForExistence(timeout: 20), "the timer")
        XCTAssertTrue(app.staticTexts["callElapsed"].label.contains(":"), app.staticTexts["callElapsed"].label)
        XCTAssertEqual("1 person", app.staticTexts["callPeople"].label)
        XCTAssertTrue(app.descendants(matching: .any)["selfView"].firstMatch.exists, "oneself, small")
        // Two more of the owner's devices join: one large, one in the strip.
        var others: [String] = []
        for _ in 0..<2 {
            let joined = Self.api("POST", "/calls/rooms/\(roomID)/join", "{}", session: owner)
            XCTAssertEqual(200, joined.0, joined.1)
            others.append(try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(joined.1.utf8)) as? [String: Any])?["session"] as? String))
        }
        XCTAssertTrue(app.descendants(matching: .any)["speakerTile"].firstMatch.waitForExistence(timeout: 30), "the one large; screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.descendants(matching: .any)["callStrip"].firstMatch.waitForExistence(timeout: 20), "the strip; screen:\n\(app.debugDescription)")
        app.buttons["mute"].tap()
        attach(app, "call")
        app.buttons["hangUp"].tap()

        // Calls: the call going on (the other devices are still in it) and the rooms to call in.
        for s in others { _ = Self.api("POST", "/calls/sessions/\(s)/state", #"{"muted":true,"camera":false}"#, session: owner) }
        back(app)
        app.buttons["tab-calls"].tap()
        XCTAssertTrue(app.buttons["callRoom-\(roomID)"].waitForExistence(timeout: 20), "the room to call in; screen:\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["liveCall-\(roomID)"].waitForExistence(timeout: 20), "the call going on; screen:\n\(app.debugDescription)")
        attach(app, "calls")
        for s in others { _ = Self.api("POST", "/calls/sessions/\(s)/leave", "{}", session: owner) }

        // Drive: a document opens from More and stays open. (It once
        // reopened itself in a loop whenever More was drawn again, so a
        // comment being typed was lost.) Then the comment is sent.
        let doc = Self.api("POST", "/docs/documents", #"{"parent":"","name":"Site visit notes"}"#, session: owner)
        XCTAssertEqual(200, doc.0, doc.1)
        app.buttons["tab-more"].tap()
        tap(app, "drive")
        XCTAssertTrue(app.navigationBars["Drive"].waitForExistence(timeout: 10), "the Drive section")
        let row = app.staticTexts["Site visit notes"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the document in Drive; screen:\n\(app.debugDescription)")
        row.tap()
        XCTAssertTrue(app.navigationBars["Site visit notes"].waitForExistence(timeout: 20), "the document opened; screen:\n\(app.debugDescription)")
        let field = app.descendants(matching: .any)["comment"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the comment box")
        field.tap()
        app.typeText("Check the north wall")
        // The bell refreshes More meanwhile; the screen and the typing stay.
        sleep(12)
        XCTAssertTrue(app.navigationBars["Site visit notes"].exists, "the document closed or reopened; screen:\n\(app.debugDescription)")
        XCTAssertEqual("Check the north wall", field.value as? String, "the comment being typed was lost (the screen was made again)")
        app.buttons["sendComment"].tap()
        XCTAssertTrue(app.staticTexts["Check the north wall"].waitForExistence(timeout: 20), "the comment sent; screen:\n\(app.debugDescription)")
        attach(app, "drive-doc")
        back(app)
        XCTAssertTrue(app.navigationBars["Drive"].waitForExistence(timeout: 10), "back in Drive")
        back(app)
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 10), "back in More")
    }

    /// A PNG of one pixel.
    static let onePixel = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    /// A file into the owner's Drive (as the web uploads it); its id.
    private static func upload(name: String, png: Data, session: String) throws -> String {
        let started = api("POST", "/drive/uploads", "{\"name\":\"\(name)\",\"size\":\(png.count),\"mime\":\"image/png\",\"parent\":\"\"}", session: session)
        let up = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(started.1.utf8)) as? [String: Any])?["id"] as? String, started.1)
        let env = ProcessInfo.processInfo.environment
        var r = URLRequest(url: URL(string: env["ORTUS_SERVER"]! + "/api/v1/drive/uploads/\(up)/parts/0")!)
        r.httpMethod = "PUT"
        r.httpBody = png
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        r.setValue("ortus", forHTTPHeaderField: "X-Requested-With")
        r.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization")
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { _, _, _ in done.signal() }.resume()
        done.wait()
        let finished = api("POST", "/drive/uploads/\(up)/finish", "{}", session: session)
        return try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(finished.1.utf8)) as? [String: Any])?["id"] as? String, finished.1)
    }

    /// The owner's API, blocking (the test runner's thread).
    private static func api(_ method: String, _ path: String, _ body: String? = nil, session: String) -> (Int, String) {
        let env = ProcessInfo.processInfo.environment
        var r = URLRequest(url: URL(string: env["ORTUS_SERVER"]! + "/api/v1" + path)!)
        r.httpMethod = method
        if let body {
            r.httpBody = Data(body.utf8)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        r.setValue("ortus", forHTTPHeaderField: "X-Requested-With")
        r.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization")
        let done = DispatchSemaphore(value: 0)
        var out = (0, "")
        URLSession.shared.dataTask(with: r) { data, response, _ in
            out = ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data ?? Data(), as: UTF8.self))
            done.signal()
        }.resume()
        done.wait()
        return out
    }

    /// Another device of the owner, in this test: the end-to-end library
    /// signed in with the owner's session.
    private final class OwnerHTTP: OrtusE2E.Transport, @unchecked Sendable {
        let session: String
        init(session: String) { self.session = session }
        func http(method: String, path: String, body: String?) throws -> HttpResponse {
            let (status, text) = WelcomeTests.api(method, path, body, session: session)
            return HttpResponse(status: UInt16(clamping: status), body: text)
        }
    }

    /// An end-to-end room on the phone: another device of the same person
    /// writes in it and the phone opens it; what the phone writes opens on
    /// the other device. The server keeps no text of either.
    func testAnEndToEndRoomOpensAndSends() throws {
        try need("ORTUS_SERVER", "ORTUS_OWNER_SESSION", "ORTUS_OWNER_TOTP")
        let env = ProcessInfo.processInfo.environment
        let owner = env["ORTUS_OWNER_SESSION"]!
        XCTAssertEqual(200, Self.api("PATCH", "/chat/policy", #"{"encryptedRooms":true}"#, session: owner).0, "the policy")
        let made = Self.api("POST", "/chat/rooms", #"{"kind":"channel","name":"sealed-plans","encrypted":true}"#, session: owner)
        XCTAssertEqual(200, made.0, made.1)
        let room = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(made.1.utf8)) as? [String: Any])?["id"] as? String)
        let rooms = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(Self.api("GET", "/chat/rooms", session: owner).1.utf8)) as? [String: Any])
        let me = try XCTUnwrap(rooms["me"] as? String)
        let user = String(me.dropFirst().split(separator: ":", maxSplits: 1)[0])
        let serverName = String(me.split(separator: ":", maxSplits: 1)[1])

        // The phone, signed in as the owner with a phone sign-in code.
        let session = try Self.freshOwnerSession()
        let linked = Self.api("POST", "/me/phone-link", "{}", session: session)
        let link = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(linked.1.utf8)) as? [String: Any])?["link"] as? String, linked.1)
        let code = String(link.split(separator: "p=").last ?? "")
        let app = app()
        app.launchEnvironment["ORTUS_SERVER"] = ""
        app.launchEnvironment["ORTUS_CODE"] = ""
        app.launch()
        XCTAssertTrue(app.textFields["code"].waitForExistence(timeout: 20))
        var open = URLComponents()
        open.scheme = "ortus"
        open.host = "signin"
        open.queryItems = [URLQueryItem(name: "server", value: env["ORTUS_SERVER"]), URLQueryItem(name: "code", value: code)]
        XCUIDevice.shared.system.open(open.url!)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if springboard.buttons["Open"].waitForExistence(timeout: 5) { springboard.buttons["Open"].tap() }
        confirmLink(app)
        XCTAssertTrue(app.buttons["makeKey"].waitForExistence(timeout: 30), "not signed in; screen:\n\(app.debugDescription)")
        app.buttons["makeKey"].tap()
        XCTAssertTrue(app.buttons["tab-chat"].waitForExistence(timeout: 20))
        app.buttons["tab-chat"].tap()
        let channel = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'sealed-plans'")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 20), "the room; screen:\n\(app.debugDescription)")
        channel.tap()
        // Opening the room publishes this phone's keys.
        XCTAssertTrue(app.textFields["message"].waitForExistence(timeout: 30), "the sealed room; screen:\n\(app.debugDescription)")
        XCTAssertFalse(app.otherElements["locked"].exists, "the phone could not make its keys")
        // The header's lock; no call and no Attach in an end-to-end room.
        XCTAssertTrue(app.descendants(matching: .any)["e2eLock"].firstMatch.exists, "the lock in the header")
        XCTAssertFalse(app.buttons["call"].exists, "a call in an end-to-end room")
        XCTAssertFalse(app.buttons["attach"].exists, "Attach in an end-to-end room")
        // Recovery: not set up yet, so the phone sets it up and shows the key once.
        app.buttons["recoveryOpen"].tap()
        XCTAssertTrue(app.buttons["recoverySetUp"].waitForExistence(timeout: 20), "the recovery sheet; screen:\n\(app.debugDescription)")
        // This organisation has no escrow key: set-up names none. (A signed
        // one needs an administrator's browser to sign it with their master
        // key, which the test server's setup cannot do.)
        XCTAssertFalse(app.descendants(matching: .any)["recoveryEscrow"].firstMatch.exists, "an escrow key named where there is none; screen:\n\(app.debugDescription)")
        app.buttons["recoverySetUp"].tap()
        let shownKey = app.descendants(matching: .any)["recoveryKeyShown"].firstMatch
        XCTAssertTrue(shownKey.waitForExistence(timeout: 40), "the recovery key; screen:\n\(app.debugDescription)")
        // Saved: the key is not shown again; recovery is set up, with this phone vouched for.
        app.buttons["recoverySaved"].tap()
        XCTAssertTrue(app.buttons["verifyMine"].waitForExistence(timeout: 20), "recovery set up on this phone; screen:\n\(app.debugDescription)")
        XCTAssertFalse(shownKey.exists, "the recovery key shown again")
        app.buttons["Close"].firstMatch.tap()
        // The room is open once the server lists the phone's device.
        let listed = expectation(for: NSPredicate { _, _ in Self.api("GET", "/chat/rooms/\(room)/devices", session: owner).1.contains("\"PHONE") }, evaluatedWith: nil)
        wait(for: [listed], timeout: 30)

        // The other device writes; the phone opens it.
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("e2e-peer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        let peer = try OrtusE2e.open(storeDir: store.path, passphrase: "peer passphrase", user: user, device: "TESTPEER", serverName: serverName, transport: OwnerHTTP(session: owner))
        let sent = try peer.send(room: room, text: "Shelter list for District 4 is ready", thread: nil)
        let kept = Self.api("GET", "/chat/rooms/\(room)/messages", session: owner).1
        XCTAssertFalse(kept.contains("Shelter list"), "the server keeps no text")
        app.textFields["message"].tap()
        app.textFields["message"].typeText("Received, thank you")
        app.buttons["sendChat"].tap()
        XCTAssertTrue(app.staticTexts["Shelter list for District 4 is ready"].waitForExistence(timeout: 40), "the other device's message, opened; screen:\n\(app.debugDescription)")
        attach(app, "sealed-room")

        // What the phone wrote opens on the other device.
        _ = try peer.inbox()
        let all = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(Self.api("GET", "/chat/rooms/\(room)/messages", session: owner).1.utf8)) as? [String: Any])
        let messages = (all["messages"] as? [[String: Any]]) ?? []
        let texts = messages.filter { ($0["id"] as? String) != sent && $0["sealed"] != nil }.compactMap { m -> String? in
            guard let data = try? JSONSerialization.data(withJSONObject: m) else { return nil }
            return try? peer.decrypt(room: room, messageJson: String(decoding: data, as: UTF8.self)).text
        }
        XCTAssertTrue(texts.contains("Received, thank you"), "the phone's message did not open on the other device: \(texts)")

        // The other device answers in a thread: the open room shows it by
        // itself (no touch: it looks every few seconds), and the thread opens.
        _ = try peer.send(room: room, text: "District 5 needs one too", thread: sent)
        let replies = app.descendants(matching: .any)["thread-\(sent)"].firstMatch
        let counted = expectation(for: NSPredicate(format: "label CONTAINS '1'"), evaluatedWith: replies)
        wait(for: [counted], timeout: 30)
        replies.tap()
        XCTAssertTrue(app.staticTexts["District 5 needs one too"].waitForExistence(timeout: 20), "the thread, opened; screen:\n\(app.debugDescription)")

        // The other device asks to verify: the phone says who asks (the
        // person themself, that device), wherever the phone is.
        let devices = Self.api("GET", "/chat/rooms/\(room)/devices", session: owner).1
        let phoneDevice = try XCTUnwrap(devices.range(of: #""PHONE[A-Za-z0-9_-]*""#, options: .regularExpression).map { String(devices[$0].dropFirst().dropLast()) }, "the phone's device id: \(devices)")
        _ = try peer.verifyDevice(user: me, device: phoneDevice)
        let who = app.descendants(matching: .any)["verifyWho"].firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 30), "the incoming verification, with who asks; screen:\n\(app.debugDescription)")
        XCTAssertTrue(who.label.contains("TESTPEER"), "who asks: \(who.label)")
        attach(app, "verify-who")
        app.buttons["verifyDecline"].tap()
        try? peer.forget()
    }

    /// The owner signs in with a password and the authenticator's code.
    func testAPasswordAndACode() throws {
        try need("ORTUS_SERVER", "ORTUS_OWNER_TOTP")
        let app = app()
        app.launchEnvironment["ORTUS_CODE"] = ""
        app.launch()
        app.buttons["togglePassword"].tap()
        app.textFields["email"].tap()
        app.textFields["email"].typeText("taras@ministry.example")
        app.secureTextFields["password"].tap()
        app.secureTextFields["password"].typeText("flood-plan-2026-ministry")
        app.buttons["signIn"].tap()
        XCTAssertTrue(app.textFields["totp"].waitForExistence(timeout: 20), app.staticTexts["error"].exists ? app.staticTexts["error"].label : "no code step")
        let field = app.textFields["totp"]
        field.tap()
        // The code first; Return only once the field holds all of it (typed
        // together, Return could come before the last digit reached the app,
        // which then ignores it). The keyboard covers the button on a short
        // screen, so the button is the fallback.
        let code = Self.totp(ProcessInfo.processInfo.environment["ORTUS_OWNER_TOTP"]!)
        // The simulator can drop keys typed before its keyboard is up: wait
        // for it, and type again (after clearing) until the field holds the code.
        _ = app.keyboards.element.waitForExistence(timeout: 10)
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        var held = ""
        for _ in 0..<3 {
            // Typing goes nowhere until the field has the focus.
            if !((field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false) {
                field.tap()
                _ = XCTWaiter().wait(for: [expectation(for: focused, evaluatedWith: field)], timeout: 5)
            }
            field.typeText(code)
            let value = field.value as? String ?? ""
            held = value == field.placeholderValue ? "" : value
            if held == code { break }
            if !held.isEmpty { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: held.count)) }
        }
        XCTAssertEqual(code, held, "the code is in the field; screen:\n\(app.debugDescription)")
        field.typeText("\n")
        if !app.buttons["makeKey"].waitForExistence(timeout: 5), app.buttons["signInCode"].isHittable {
            app.buttons["signInCode"].tap()
        }
        // Not yet her key: the phone offers to become it.
        XCTAssertTrue(app.buttons["makeKey"].waitForExistence(timeout: 20), app.staticTexts["error"].exists ? app.staticTexts["error"].label : "not signed in")
    }

    /// The owner's new session: the password, then the authenticator's
    /// code of a new 30-second step (an earlier test may have used this one).
    private static func freshOwnerSession() throws -> String {
        let env = ProcessInfo.processInfo.environment
        func post(_ path: String, _ body: [String: String]) throws -> [String: Any] {
            var r = URLRequest(url: URL(string: env["ORTUS_SERVER"]! + "/api/v1" + path)!)
            r.httpMethod = "POST"
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("ortus", forHTTPHeaderField: "X-Requested-With")
            let done = DispatchSemaphore(value: 0)
            var data = Data()
            URLSession.shared.dataTask(with: r) { d, _, _ in data = d ?? Data(); done.signal() }.resume()
            done.wait()
            guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NSError(domain: "ortus", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(path): \(String(decoding: data, as: UTF8.self))"])
            }
            return answer
        }
        let ticket = try post("/session/password", ["email": "taras@ministry.example", "password": "flood-plan-2026-ministry"])["ticket"] as? String ?? ""
        let step = Int(Date().timeIntervalSince1970 / 30)
        while Int(Date().timeIntervalSince1970 / 30) == step { usleep(250_000) }
        let signedIn = try post("/session/code", ["ticket": ticket, "code": totp(env["ORTUS_OWNER_TOTP"]!)])
        guard let token = signedIn["session_token"] as? String else {
            throw NSError(domain: "ortus", code: 2, userInfo: [NSLocalizedDescriptionKey: "no session: \(signedIn)"])
        }
        return token
    }

    private static func totp(_ secret: String) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, value = 0
        var key = Data()
        for c in secret.uppercased() where c != "=" {
            value = (value << 5) | (alphabet.firstIndex(of: c) ?? 0)
            bits += 5
            if bits >= 8 { key.append(UInt8((value >> (bits - 8)) & 0xff)); bits -= 8 }
        }
        var counter = UInt64(Date().timeIntervalSince1970 / 30).bigEndian
        let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: Data(bytes: &counter, count: 8), using: SymmetricKey(data: key)))
        let o = Int(mac[19] & 15)
        let n = (UInt32(mac[o] & 0x7f) << 24) | (UInt32(mac[o + 1]) << 16) | (UInt32(mac[o + 2]) << 8) | UInt32(mac[o + 3])
        return String(format: "%06d", n % 1_000_000)
    }

    /** S2.4: the IT administrator fixes the failed mailbox imports from the phone. */
    func testAnAdministratorFixesImports() throws {
        try need("ORTUS_SERVER", "ORTUS_ADMIN_CODE", "ORTUS_IMPORT_PASSWORDS", "ORTUS_OWNER_SESSION")
        let code = ProcessInfo.processInfo.environment["ORTUS_ADMIN_CODE"]!
        let app = app()
        app.launchEnvironment["ORTUS_CODE"] = code
        app.launch()
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["makeKey"].waitForExistence(timeout: 20))
        app.buttons["makeKey"].tap()
        XCTAssertTrue(app.buttons["tab-more"].waitForExistence(timeout: 20))
        app.buttons["tab-more"].tap()
        tap(app, "admin")
        // The import fails on its own; pull to look again until it shows.
        let ask = app.buttons["askOwners"]
        let both = app.staticTexts["2 mailboxes failed"]
        for _ in 0..<12 where !both.exists {
            app.swipeDown()
            _ = both.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(both.exists, "two failures")
        attach(app, "s2.4-admin")
        ask.tap()
        XCTAssertTrue(app.staticTexts["The owners have a reconnect link in their inbox."].waitForExistence(timeout: 20))
        // He puts in the right passwords and retries both.
        let right = Dictionary(uniqueKeysWithValues: ProcessInfo.processInfo.environment["ORTUS_IMPORT_PASSWORDS"]!.split(separator: ",").map { pair -> (String, String) in
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return (parts[0], parts[1])
        })
        for login in right.keys.sorted() {
            let field = app.secureTextFields["password-\(login)"]
            XCTAssertTrue(field.waitForExistence(timeout: 10), login)
            field.tap()
            field.typeText(right[login]!)
            tap(app, "retry-\(login)")
            XCTAssertTrue(app.staticTexts["Trying again."].waitForExistence(timeout: 20), login)
        }
        // Both copy: nothing fails again (a wrong password fails in seconds).
        let normal = app.staticTexts["All systems normal"]
        for _ in 0..<12 where !normal.exists {
            app.swipeDown()
            _ = normal.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(normal.exists, "the imports still fail")
        // And the mail came: both accounts copied, each with its old mail
        // (asked of the server, as the owner).
        var states = ""
        for _ in 0..<90 {
            states = try Self.importStates()
            if states == "olha.old@ministry.example:done:1,petro.old@ministry.example:done:1" { break }
            sleep(1)
        }
        XCTAssertEqual("olha.old@ministry.example:done:1,petro.old@ministry.example:done:1", states)
    }

    /// Each import account as login:state:copied, from the server.
    private static func importStates() throws -> String {
        let env = ProcessInfo.processInfo.environment
        var request = URLRequest(url: URL(string: env["ORTUS_SERVER"]! + "/api/v1/mail/admin/imports")!)
        request.setValue("Bearer \(env["ORTUS_OWNER_SESSION"]!)", forHTTPHeaderField: "Authorization")
        let done = DispatchSemaphore(value: 0)
        var body = Data()
        URLSession.shared.dataTask(with: request) { data, _, _ in body = data ?? Data(); done.signal() }.resume()
        done.wait()
        struct Imports: Decodable { struct Import: Decodable { let accounts: [Account] }; struct Account: Decodable { let login: String; let state: String; let copied: Int? }; let imports: [Import] }
        let imports = try JSONDecoder().decode(Imports.self, from: body)
        return imports.imports.flatMap(\.accounts).map { "\($0.login):\($0.state):\(min($0.copied ?? 0, 1))" }.sorted().joined(separator: ",")
    }

    /// The first screen in every language; Arabic right to left.
    func testJoinScreenInEveryLanguage() {
        let titles = ["en": "Join your organisation", "pl": "Dołącz do organizacji", "uk": "Приєднайтеся до організації", "de": "Ihrer Organisation beitreten", "fr": "Rejoindre votre organisation", "ar": "انضم إلى مؤسستك", "es": "Únase a su organización", "it": "Entri nella Sua organizzazione"]
        for (language, title) in titles {
            let app = app(language)
            app.launchEnvironment["ORTUS_SERVER"] = ""
            app.launchEnvironment["ORTUS_CODE"] = ""
            app.launch()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10), language)
            // The mark sits at the start: the left in seven languages, the
            // right in Arabic.
            let mark = app.otherElements["mark"].frame
            if language == "ar" {
                XCTAssertGreaterThan(mark.midX, app.frame.midX, "right to left")
                attach(app, "join-ar")
            } else {
                XCTAssertLessThan(mark.midX, app.frame.midX, language)
            }
            app.terminate()
        }
    }

    /// The link names its installation; the person says yes. A tap the
    /// simulator drops under load (the question still there long after)
    /// is made again: a taken one removes the question, so none is taken twice.
    private func confirmLink(_ app: XCUIApplication) {
        let confirm = app.buttons["confirmLink"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 20), "the link's installation to confirm")
        let gone = NSPredicate(format: "exists == false")
        for _ in 0..<3 where confirm.exists {
            if confirm.isHittable { confirm.tap() }
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: confirm)], timeout: 10)
        }
        XCTAssertFalse(confirm.exists, "the link's installation still asks; screen:\n\(app.debugDescription)")
    }

    /// Taps the element with this identifier, whatever kind it is, scrolling
    /// the list to it when it is below the screen.
    private func tap(_ app: XCUIApplication, _ id: String) {
        let element = app.descendants(matching: .any)[id].firstMatch
        for _ in 0..<4 where !element.exists || !element.isHittable {
            if element.waitForExistence(timeout: 5), element.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists, "\(id) is not on screen:\n\(app.debugDescription)")
        element.tap()
    }

    /// Back one screen: the navigation bar's back button (the first
    /// button of a bar may be another screen's, under a sheet).
    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons["BackButton"].firstMatch
        if button.waitForExistence(timeout: 5), button.isHittable {
            button.tap()
        } else {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
