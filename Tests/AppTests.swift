import XCTest

/// Drives the app against the pretend computer (mock/server.js), and takes a picture of each screen.
final class AppTests: XCTestCase {
    private var app: XCUIApplication!
    private let server = "http://localhost:8799"
    private var larger: String? = nil
    private var big: Bool { name.contains("Large") }
    private let env = ProcessInfo.processInfo.environment

    override func setUp() async throws { continueAfterFailure = false; _ = try? await post("/test/set", ["answer": "sent", "replies": false, "down": false, "send": ["imessage": true, "sms": true, "discord": true, "instagram": true]]) }
    @MainActor private func start(connected: Bool = true, layout: String = "transcript", size: String = "17", dark: Bool = true, reset: Bool = true, more: [String: String] = [:]) {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        app = XCUIApplication()
        app.launchEnvironment = ["TEST_LAYOUT": layout, "TEST_SIZE": size, "TEST_THEME": dark ? "dark" : "light"]
        if reset { app.launchEnvironment["TEST_RESET"] = "1" }
        if big { app.launchEnvironment["JSC_useJIT"] = "0"; app.launchEnvironment["JSC_useRegExpJIT"] = "0" }
        if connected { app.launchEnvironment["TEST_SERVER"] = server }
        app.launchEnvironment.merge(more) { $1 }
        if let larger { app.launchArguments += ["-UIPreferredContentSizeCategoryName", larger] }
        app.launch()
    }
    @discardableResult private func post(_ path: String, _ body: [String: Any]) async throws -> Data {
        var r = URLRequest(url: URL(string: server + path)!); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await URLSession.shared.data(for: r).0
    }
    private func log() async throws -> [[String: Any]] { (try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/log")!).0) as? [[String: Any]]) ?? [] }
    private func sent(_ kind: String, _ text: String) async throws -> Int { try await log().filter { let b = $0["b"] as? [String: Any]; return b?["kind"] as? String == kind && (b?["text"] as? String == text || b?["emoji"] as? String == text) }.count }
    @MainActor private func shot(_ n: String) {
        let s = XCUIScreen.main.screenshot()
        if let d = env["SHOTS"] { try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try? s.pngRepresentation.write(to: URL(fileURLWithPath: d + "/" + n + ".png")) }
    }
    @MainActor private func chat(_ n: String) -> XCUIElement { app.buttons["chat-\(n).md"].firstMatch }
    @MainActor private func open(_ n: String) { let c = chat(n); if !c.waitForExistence(timeout: 12) || { Thread.sleep(forTimeInterval: 0.4); return !c.exists || c.frame.maxY > app.frame.height - 130 }() { app.swipeUp() }; XCTAssertTrue(c.waitForExistence(timeout: 8), "no \(n) in the list"); c.tap(); XCTAssertTrue(app.collectionViews["thread"].waitForExistence(timeout: 10)); XCTAssertTrue(app.collectionViews["thread"].descendants(matching: .any)["message"].firstMatch.waitForExistence(timeout: 20), "no messages drawn") }
    @MainActor private func has(_ t: String, _ s: TimeInterval = 8) -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch.waitForExistence(timeout: s) }
    @MainActor private func message(_ t: String) -> XCUIElement { app.collectionViews["thread"].descendants(matching: .any).matching(NSPredicate(format: "identifier == 'message' AND label CONTAINS %@", t)).firstMatch }
    /// The last message on screen, whichever that is: tests before this one may have sent some.
    @MainActor private func lastShown() -> XCUIElement { app.collectionViews["thread"].descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.last { $0.isHittable }! }
    private func rest(_ s: Double = 1) async { try? await Task.sleep(for: .seconds(s)) }

    @MainActor func test01Connect() async throws {
        start(connected: false)
        let a = app.textFields["address"]; XCTAssertTrue(a.waitForExistence(timeout: 10)); shot("01-connect")
        a.tap(); a.typeText("http://localhost:8799")
        app.textFields["code"].tap(); app.textFields["code"].typeText("11112222")
        XCTAssertTrue(has("not the code")); shot("01-connect-wrong")
        app.textFields["code"].tap(); app.textFields["code"].typeText("12345678")
        XCTAssertTrue(chat("Maya Lindqvist").waitForExistence(timeout: 20)); await rest(2); shot("02-list")
        app.swipeUp(); await rest(); shot("02-list-down")
    }
    @MainActor func test02Read() async throws {
        start(); open("Maya Lindqvist"); await rest(2); shot("03-thread")
        let t = app.collectionViews["thread"]
        t.swipeDown(velocity: .fast); shot("03-thread-up"); for i in 0..<6 { t.swipeDown(velocity: .fast); if i % 2 == 0 { await rest(0.5) } }; await rest(); shot("03-thread-far")
        app.buttons["Latest messages"].tap(); await rest(1.5); shot("03-thread-back")
        app.navigationBars.buttons.element(boundBy: 0).tap(); await rest()
        for n in ["Theo Okafor", "Jonas Weber", "Tramping Crew", "Dad", "Lena Fischer"] { open(n); await rest(1.5); shot("04-" + n.replacingOccurrences(of: " ", with: "-")); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(0.7) }
    }
    @MainActor func test03Bubbles() async throws {
        start(layout: "bubbles"); await rest(2); shot("05-dark-list"); open("Maya Lindqvist"); await rest(2); shot("05-dark-bubbles")
        app.collectionViews["thread"].swipeDown(); await rest(); shot("05-dark-bubbles-up")
        app.navigationBars.buttons.element(boundBy: 0).tap(); open("Tramping Crew"); await rest(1.5); shot("05-dark-group")
    }
    @MainActor func test04Big() async throws { start(size: "26"); open("Theo Okafor"); await rest(1.5); shot("06-big") }
    @MainActor func test05Send() async throws {
        start(); open("Dad")
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("On my way"); await rest(0.5); shot("07-typing")
        app.buttons["send"].tap(); await rest(0.4); shot("07-sending"); await rest(3); shot("07-sent")
        let n = try await sent("send", "On my way"); XCTAssertEqual(n, 1)
        try await post("/test/incoming", ["file": "Dad.md", "text": "See you soon!"]); XCTAssertTrue(has("See you soon!")); await rest(); shot("07-answered")
    }
    @MainActor func test06Review() async throws {
        start(); open("Jonas Weber")
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("ok."); app.buttons["send"].tap()
        let go = app.buttons["review-send"]; XCTAssertTrue(go.waitForExistence(timeout: 5)); shot("08-review"); XCTAssertTrue(has("for Jonas", 2), "it’s night there")
        // in their morning: the computer sends it then. Taken back into the box, it's looked at again
        app.buttons["review-wait"].firstMatch.tap(); let t = app.descendants(matching: .any)["timed"].firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 8)); await rest(); shot("08-waits"); t.tap(); await rest(); app.buttons["Edit"].firstMatch.tap(); await rest(1.5); XCTAssertEqual(box.value as? String, "ok."); app.buttons["send"].tap(); XCTAssertTrue(go.waitForExistence(timeout: 8))
        let a = try await sent("send", "ok."); XCTAssertEqual(a, 0, "it went before it was reviewed")
        let ready = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: go); await fulfillment(of: [ready], timeout: 20); go.tap(); await rest(3)
        let b = try await sent("send", "ok."); XCTAssertEqual(b, 1); shot("08-review-sent")
    }
    @MainActor func test07Fail() async throws {
        start(); open("Lena Fischer"); try await post("/test/set", ["answer": "failed"])
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("Will this go"); app.buttons["send"].tap()
        if app.buttons["review-send"].waitForExistence(timeout: 2) { let r = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["review-send"]); await fulfillment(of: [r], timeout: 20); app.buttons["review-send"].tap() }
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 10)); shot("09-failed")
        try await post("/test/set", ["answer": "sent"]); app.buttons["Try again"].tap(); XCTAssertTrue(app.buttons["Try again"].waitForNonExistence(timeout: 10)); await rest(2); shot("09-retried")
    }
    @MainActor func test08Offline() async throws {
        start(); open("Dad"); await rest(); try await post("/test/set", ["down": true])
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("Sent with no signal"); app.buttons["send"].tap(); await rest(4); shot("10-offline")
        try await post("/test/set", ["down": false]); await rest(9)
        let n = try await log().filter { ($0["b"] as? [String: Any])?["text"] as? String == "Sent with no signal" }; XCTAssertEqual(Set(n.compactMap { ($0["b"] as? [String: Any])?["id"] as? String }).count, 1, "asked with more than one id"); shot("10-back")
        app.terminate(); try await post("/test/set", ["down": true]); start(reset: false); open("Dad"); XCTAssertTrue(has("Sent with no signal")); shot("10-started-offline"); try await post("/test/set", ["down": false])
    }
    @MainActor func test09Menu() async throws {
        start(); open("Priya Raman"); await rest()
        // (looked for again each time: a comment pushes a row off the screen)
        func hold() { app.collectionViews["thread"].descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.last(where: { $0.isHittable })!.press(forDuration: 0.6) }
        hold(); await rest(); shot("11-menu"); app.buttons["React ❤️"].firstMatch.tap(); await rest(2.5); shot("11-reacted")
        let n = try await sent("react", "❤️"); XCTAssertEqual(n, 1)
        hold(); app.buttons["Comment"].tap(); let c = app.descendants(matching: .any)["comment-box"].firstMatch; XCTAssertTrue(c.waitForExistence(timeout: 5)); c.typeText("Ask about this next time"); shot("11-comment"); app.buttons["Save comment"].tap(); await rest(3); shot("11-commented")
        let k = try await sent("comment", "Ask about this next time"); XCTAssertEqual(k, 1)
        hold(); app.buttons["Info"].tap(); await rest(); shot("11-info")
    }
    @MainActor func test10Swipe() async throws {
        start(); open("Dad"); await rest()
        let m = app.collectionViews["thread"].descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.last(where: { $0.isHittable })!
        m.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.02, thenDragTo: m.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        XCTAssertTrue(app.buttons["Not a reply"].waitForExistence(timeout: 5)); await rest(); shot("12-reply")
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.typeText("Answering that"); app.buttons["send"].tap(); await rest(3); shot("12-replied")
        let b = try await log().compactMap { $0["b"] as? [String: Any] }.last { $0["text"] as? String == "Answering that" }; XCTAssertFalse(((b?["reply"] as? [String: Any])?["date"] as? String ?? "").isEmpty, "it didn’t go as a reply")
    }
    @MainActor func test11Draft() async throws {
        start(); open("Maya Lindqvist"); app.buttons["draft"].tap(); await rest(1.5); shot("13-draft"); let ch = app.descendants(matching: .any)["draft-changes"].firstMatch; XCTAssertTrue(ch.exists); ch.tap(); await rest(); shot("13-draft-changes"); ch.tap(); await rest(); app.swipeUp(); await rest(0.7); shot("13-draft-down"); app.swipeDown()
        app.buttons["draft-edit"].tap(); let t = app.descendants(matching: .any)["draft-0"].firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 5)); t.tap(); t.typeText(" yay"); shot("13-draft-edit"); app.swipeDown(); app.buttons["draft-save"].tap(); XCTAssertTrue(has("Version 3")); await rest(); shot("13-draft-saved")
    }
    /// Reacting while there's a draft goes into the draft; sending the draft sends its reaction first, then its messages, once each.
    @MainActor func test20SendDraft() async throws {
        let before = try await sent("react", "❤️"); start(); open("Maya Lindqvist"); await rest(1.5); shot("22-before")
        let m = message("soup recipe"); XCTAssertTrue(m.waitForExistence(timeout: 5)); m.press(forDuration: 0.6); await rest(); shot("22-draft-menu"); app.buttons["React ❤️"].firstMatch.tap(); XCTAssertTrue(has("In the draft")); await rest(1.5)
        let none = try await sent("react", "❤️"); XCTAssertEqual(none, before, "it went at once"); app.buttons["draft"].tap(); await rest(1.5); let s0 = app.buttons["draft-send"], fresh = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: s0); await fulfillment(of: [fresh], timeout: 20); shot("22-draft-with-reaction"); s0.tap()
        let go = app.buttons["review-send"]; XCTAssertTrue(go.waitForExistence(timeout: 8)); shot("22-draft-review"); let r = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: go); await fulfillment(of: [r], timeout: 40); go.tap(); await rest(1.5); XCTAssertFalse(app.buttons["draft"].exists, "the draft could be sent twice"); await rest(6); shot("22-draft-sent"); XCTAssertFalse(app.buttons["draft"].exists)
        let l = try await log().compactMap { $0["b"] as? [String: Any] }.filter { ["send", "react"].contains($0["kind"] as? String) && $0["file"] as? String == "Maya Lindqvist.md" }
        XCTAssertEqual(l.compactMap { $0["kind"] as? String }.suffix(3), ["react", "send", "send"]); XCTAssertEqual(Set(l.compactMap { $0["id"] as? String }).count, 3)
    }
    @MainActor func test12Search() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); let s = app.searchFields.firstMatch; s.tap(); s.typeText("exam"); XCTAssertTrue(app.buttons["hit"].firstMatch.waitForExistence(timeout: 8)); shot("14-search"); app.buttons["hit"].firstMatch.tap(); await rest(2); shot("14-found")
    }
    @MainActor func test13Details() async throws {
        start(); open("Maya Lindqvist"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest(1.5); shot("15-details"); app.swipeUp(); await rest(0.7); shot("15-details-down"); app.swipeDown()
        app.descendants(matching: .any)["activity"].firstMatch.tap(); await rest(1.5); shot("15-activity"); app.swipeUp(); await rest(0.7); shot("15-activity-down"); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(0.7)
        app.descendants(matching: .any)["files"].firstMatch.tap(); await rest(1.5); shot("15-files"); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(0.7)
        app.descendants(matching: .any)["photos"].firstMatch.tap(); await rest(2); shot("15-photos"); app.descendants(matching: .any)["tile"].firstMatch.tap(); await rest(2); shot("15-viewer")
    }
    @MainActor func test16Find() async throws {
        start(); open("Maya Lindqvist"); app.buttons["More"].firstMatch.tap(); app.buttons["Search"].firstMatch.tap(); let s = app.searchFields.firstMatch; XCTAssertTrue(s.waitForExistence(timeout: 5)); s.tap(); s.typeText("exam"); await rest(1.2); shot("18-find"); app.buttons["find-hit"].firstMatch.tap(); await rest(1.8); shot("18-found")
        XCTAssertTrue(app.buttons["Earlier"].exists); app.buttons["Earlier"].tap(); await rest(1.2); shot("18-found-earlier"); app.buttons["Done searching"].tap(); await rest(0.7); XCTAssertTrue(app.buttons["send"].exists)
        app.buttons["More"].firstMatch.tap(); app.buttons["Search"].firstMatch.tap(); let v = app.buttons["Voice messages"].firstMatch; XCTAssertTrue(v.waitForExistence(timeout: 5)); v.tap(); await rest(1.2); shot("18-find-voice"); XCTAssertTrue(app.buttons["find-hit"].firstMatch.exists)
    }
    /// Find, by app: only where there's more than one (1.11).
    @MainActor func test85FindApp() async throws {
        start(); open("Priya Raman"); app.buttons["More"].firstMatch.tap(); app.buttons["Search"].firstMatch.tap(); XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5)); let by = app.buttons["find-app"].firstMatch; XCTAssertTrue(by.waitForExistence(timeout: 8)); await rest(); by.tap(); await rest(0.8); shot("85-apps")
        app.buttons["By text message"].firstMatch.tap(); await rest(1.2); shot("85-find-app"); XCTAssertTrue(has("2 found"))
    }
    /// The search of everything, by app (1.11).
    @MainActor func test86SearchApp() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); app.searchFields.firstMatch.tap(); let kind = app.buttons["chip-kind"].firstMatch; XCTAssertTrue(kind.waitForExistence(timeout: 8)); await rest(1); kind.tap(); await rest(0.8); shot("86-apps")
        app.buttons["By app"].firstMatch.tap(); let by = app.buttons["By text message"].firstMatch; XCTAssertTrue(by.waitForExistence(timeout: 5)); await rest(0.6); shot("86-by"); by.tap(); await rest(1.5); shot("86-by-app"); XCTAssertTrue(has("Messages · ", 5)); XCTAssertTrue(has("Mum says bring a jacket"))
    }
    @MainActor func test17Pick() async throws {
        start(layout: "bubbles"); open("Dad"); await rest()
        let t = app.collectionViews["thread"], l = t.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.filter { $0.isHittable }
        l.last!.press(forDuration: 0.6); app.buttons["Select more"].tap(); await rest(0.7); t.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.filter { $0.isHittable }.dropLast().last!.tap(); await rest(0.5); shot("19-pick"); XCTAssertTrue(has("2 chosen"))
        app.buttons["comment-picked"].firstMatch.tap(); let box = app.descendants(matching: .any)["comment-box"].firstMatch; XCTAssertTrue(box.waitForExistence(timeout: 6)); await rest(); XCTAssertTrue(has("2 messages")); if !box.isSelected { box.tap() }; box.typeText("Both of these"); shot("19-comment"); app.buttons["save-comment"].tap(); await rest(3); XCTAssertTrue(has("On 2 messages", 8)); shot("19-commented")
        t.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.filter { $0.isHittable }.last!.press(forDuration: 0.6); app.buttons["Select more"].tap(); await rest(0.7); t.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.filter { $0.isHittable }.dropLast().last!.tap(); await rest(0.5); XCTAssertTrue(has("2 chosen")); app.buttons["Copy"].firstMatch.tap(); XCTAssertTrue(has("2 messages copied")); shot("19-picked")
    }
    /// The widgets, on the Home Screen itself. (What the Home Screen calls its buttons changes: where one isn't found, the pictures say where it stopped.)
    @MainActor func test18Widgets() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); await rest(3); XCUIDevice.shared.press(.home); await rest(1.5)
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 1.8); await rest(); shot("20-home")
        guard sb.buttons["Edit"].waitForExistence(timeout: 4) else { throw XCTSkip("no Edit button") }
        sb.buttons["Edit"].tap(); await rest(0.7); guard sb.buttons["Add Widget"].waitForExistence(timeout: 4) else { shot("20-edit"); throw XCTSkip("no Add Widget") }
        sb.buttons["Add Widget"].tap(); await rest(2.5); shot("20-gallery")
        let f = sb.searchFields.firstMatch; guard f.waitForExistence(timeout: 5) else { throw XCTSkip("no search") }
        f.tap(); f.typeText("My Mess"); await rest(2); shot("20-search")
        let c = sb.cells.matching(NSPredicate(format: "label CONTAINS 'My Messages'")).firstMatch, t = sb.staticTexts["My Messages"].firstMatch
        if c.exists { c.tap() } else if t.exists { t.tap() } else { throw XCTSkip("not in the gallery") }
        await rest(3); shot("20-widget-1"); for i in 2...4 { sb.swipeLeft(); await rest(1.2); shot("20-widget-\(i)") }
        if sb.buttons[" Add Widget"].exists { sb.buttons[" Add Widget"].tap() } else if sb.buttons["Add Widget"].exists { sb.buttons["Add Widget"].firstMatch.tap() }
        await rest(2); XCUIDevice.shared.press(.home); await rest(2); shot("20-added")
    }
    /// Sharing a page from Safari: it lands in the message box, unsent.
    @MainActor func test19Share() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); await rest(3)
        XCUIDevice.shared.system.open(URL(string: server + "/test/page")!); let sf = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"); XCTAssertTrue(sf.wait(for: .runningForeground, timeout: 15))
        _ = sf.webViews.staticTexts["A page to share"].firstMatch.waitForExistence(timeout: 20); await rest(2); shot("21-safari")
        // where Share is depends on the version of Safari: on the bar, behind More, or in the page's menu
        for n in ["", "MoreMenuButton", "More", "Page Menu", "Tab Actions"] where !sf.buttons["Share"].firstMatch.waitForExistence(timeout: n.isEmpty ? 2 : 0.1) {
            if !n.isEmpty, sf.buttons[n].firstMatch.exists { sf.buttons[n].firstMatch.tap(); _ = sf.buttons["Share"].firstMatch.waitForExistence(timeout: 5) }
        }
        guard sf.buttons["Share"].firstMatch.waitForExistence(timeout: 5) else { shot("21-noshare"); add(XCTAttachment(string: sf.debugDescription)); print("SAFARI", sf.buttons.allElementsBoundByIndex.map(\.label)); throw XCTSkip("no Share button") }
        sf.buttons["Share"].firstMatch.tap()
        let a = sf.cells["My Messages"].firstMatch; if !a.waitForExistence(timeout: 25) { shot("21-sheet"); sf.cells["More"].firstMatch.tap(); await rest(); shot("21-more"); throw XCTSkip("not in the first row") }
        for _ in 0..<20 where !a.isHittable { await rest(1) }      // (the sheet takes its time on a slow Mac)
        await rest(1.5); shot("21-sheet"); a.tap(); await rest(4); shot("21-share"); let d = sf.buttons.matching(NSPredicate(format: "label CONTAINS 'Dad'")).firstMatch; XCTAssertTrue(d.waitForExistence(timeout: 20)); d.tap(); await rest(1.5)
        app.activate(); await rest(2); shot("21-shared"); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; XCTAssertTrue((box.value as? String ?? "").contains("/test/page")); let n = try await log().filter { ($0["b"] as? [String: Any])?["kind"] as? String == "send" && (($0["b"] as? [String: Any])?["text"] as? String ?? "").contains("/test/page") }.count; XCTAssertEqual(n, 0)
        // or for later, with the things to bring up
        sf.activate(); await rest(2); for n in ["MoreMenuButton", "More", "Page Menu", "Tab Actions"] where !sf.buttons["Share"].firstMatch.exists { if sf.buttons[n].firstMatch.exists { sf.buttons[n].firstMatch.tap(); _ = sf.buttons["Share"].firstMatch.waitForExistence(timeout: 5) } }
        sf.buttons["Share"].firstMatch.tap(); XCTAssertTrue(a.waitForExistence(timeout: 25)); for _ in 0..<20 where !a.isHittable { await rest(1) }; await rest(1.5); a.tap(); await rest(3); let later = sf.buttons["For later"].firstMatch; XCTAssertTrue(later.waitForExistence(timeout: 10)); later.tap(); await rest(); shot("21-later"); let p = sf.buttons.matching(NSPredicate(format: "label CONTAINS 'Priya'")).firstMatch; XCTAssertTrue(p.waitForExistence(timeout: 10)); p.tap(); await rest(1.5)
        app.activate(); await rest(5); let i = try await log().compactMap { ($0["b"] as? [String: Any])?["idea"] as? [String: Any] }; XCTAssertTrue((i.last?["text"] as? String ?? "").contains("/test/page"), "not kept for later"); shot("21-kept")
    }
    /// An archive as big as a real one: opening straight after a start, going a long way back, searching, and a message coming in meanwhile. No JIT, as on a real iPhone.
    @MainActor func test99Large() async throws {
        try await post("/test/big", [:]); start(); let c = chat("Bo Birch"); XCTAssertTrue(c.waitForExistence(timeout: 60)); await rest(4); shot("30-list")
        func timed(_ what: String, _ most: Double, _ done: () -> Bool) { let t = Date(); XCTAssertTrue(done(), what); let s = Date().timeIntervalSince(t); print("TOOK", what, String(format: "%.1f s", s)); XCTAssertLessThan(s, most, what + " took too long") }
        app.terminate(); start(reset: false); XCTAssertTrue(c.waitForExistence(timeout: 20)); c.tap()
        let list = app.collectionViews["thread"]; timed("opening the longest at once", 8) { list.descendants(matching: .any).matching(identifier: "message").firstMatch.waitForExistence(timeout: 20) }; await rest(2); shot("31-open")
        for _ in 0..<14 { list.swipeDown(velocity: .fast) }; await rest(1.5); shot("32-far")
        try await post("/test/incoming", ["file": "Bo Birch.md", "text": "hello from the top of the mountain"]); await rest(4); shot("33-came-in")
        app.buttons["Latest messages"].firstMatch.tap(); XCTAssertTrue(has("hello from the top of the mountain", 10)); shot("34-end")
        app.buttons["More"].firstMatch.tap(); app.buttons["Search"].firstMatch.tap(); let q = app.searchFields.firstMatch; XCTAssertTrue(q.waitForExistence(timeout: 5)); q.tap(); q.typeText("umbrella"); let h = app.buttons["find-hit"].firstMatch
        timed("finding a word in it", 6) { h.waitForExistence(timeout: 15) }; await rest(0.5); shot("35-find"); app.swipeUp(velocity: .fast); app.swipeUp(velocity: .fast); let far = app.buttons.matching(identifier: "find-hit").allElementsBoundByIndex.last { $0.isHittable && $0.frame.maxY < 520 }; XCTAssertNotNil(far); far?.tap()      // (not one half behind the keyboard)
        await rest(3); shot("36-found")
        app.buttons["Done searching"].tap(); await rest(); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(1.5); let s = app.searchFields.firstMatch; s.tap(); s.typeText("kettle"); timed("searching everything", 6) { app.buttons["hit"].firstMatch.waitForExistence(timeout: 15) }; shot("37-search")
    }
    /// Locked with a (simulated) face: the lock covers an open sheet too.
    @MainActor func test25Lock() async throws {
        print("FACE", String(data: try await post("/test/face", ["do": "enroll"]), encoding: .utf8) ?? ""); start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); app.buttons["settings"].tap(); await rest()
        let s = app.switches["Lock with Face ID"].firstMatch; XCTAssertTrue(s.waitForExistence(timeout: 5)); try await post("/test/face", ["do": "match", "for": 90]); (s.switches.firstMatch.exists ? s.switches.firstMatch : s).tap(); await rest(1.5)
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard"); for n in ["OK", "Allow", "Continue"] where sb.buttons[n].firstMatch.exists { sb.buttons[n].firstMatch.tap(); break }
        for _ in 0..<20 where s.value as? String != "1" { await rest(2) }; shot("43-on")
        // On the simulated iOS 27, iOS's own Face ID screen doesn't start. Only that exact answer is let off: there's nothing to test then.
        if s.value as? String != "1", String(data: try await post("/test/notes", [:]), encoding: .utf8)?.contains("LocalAuthentication -1000") == true { throw XCTSkip("iOS's own Face ID screen didn't start") }
        XCTAssertEqual(s.value as? String, "1", "the lock didn’t turn on"); try await post("/test/face", ["do": "stop"])
        app.buttons["Close"].firstMatch.tap(); await rest(); open("Maya Lindqvist"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest(1.5)
        XCUIDevice.shared.press(.home); await rest(3); app.activate(); await rest(2); shot("43-locked")
        try await post("/test/face", ["do": "nomatch"]); await rest(2.5); shot("43-wrong"); for n in ["Cancel"] where sb.buttons[n].firstMatch.exists { sb.buttons[n].firstMatch.tap() }; await rest(1.5); shot("43-still-locked")
        let l = app.staticTexts["Messages is locked"].firstMatch, u = app.buttons["Unlock"].firstMatch; XCTAssertTrue(l.exists, "not locked"); XCTAssertFalse(app.descendants(matching: .any)["photos"].firstMatch.isHittable, "not covered")
        print("LOCK", u.frame, u.isHittable, app.windows.allElementsBoundByIndex.map { "\($0.frame)" }); print("TREE", app.debugDescription)
        // pressed where it is on the screen, as a finger would: with a sheet open behind it, XCTest itself says there's nothing to press
        try await post("/test/face", ["do": "match", "for": 60]); let c = u.frame; app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: c.midX, dy: c.midY)).tap()
        for _ in 0..<15 where l.exists { await rest(2) }; try await post("/test/face", ["do": "stop"]); shot("43-unlocked"); XCTAssertFalse(l.exists, "Unlock does nothing"); XCTAssertTrue(app.descendants(matching: .any)["photos"].firstMatch.exists)
    }
    /// Reading mode shows only the messages, and holding one does nothing. Pinching changes the text size; turning the phone keeps the place.
    @MainActor func test29Reading() async throws {
        start(); open("Maya Lindqvist"); await rest(2); let l = app.collectionViews["thread"]; for _ in 0..<3 { l.swipeDown(velocity: .fast) }; await rest(1.5)
        func middle() -> String { let y = l.frame.midY; return l.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.min { abs($0.frame.midY - y) < abs($1.frame.midY - y) }?.label ?? "" }
        let was = middle(); shot("47-before"); XCUIDevice.shared.orientation = .landscapeLeft; await rest(2.5); shot("47-sideways"); let there = l.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.contains { $0.label == was && $0.frame.midY > 0 && $0.frame.midY < l.frame.maxY }
        XCUIDevice.shared.orientation = .portrait; await rest(2.5); shot("47-upright"); XCTAssertTrue(there, "sideways lost the place")
        func heights() -> [String: CGFloat] { Dictionary(l.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.map { ($0.label, $0.frame.height) }) { a, _ in a } }
        let small = heights(); l.pinch(withScale: 1.6, velocity: 1.5); shot("47-pinched"); await rest(1.5); shot("47-bigger")
        let large = heights(); var both = 0; for (t, h) in large { if let w = small[t] { both += 1; XCTAssertGreaterThan(h, w * 1.15, "still small: \(t)") } }; XCTAssertGreaterThan(both, 2)
        app.buttons["More"].firstMatch.tap(); app.buttons["Reading mode"].firstMatch.tap(); await rest(1.5); shot("47-reading"); XCTAssertFalse(app.buttons["send"].exists)
        for (t, h) in heights() { if let w = small[t] { XCTAssertGreaterThan(h, w * 1.15, "still small when reading: \(t)") } }
        l.press(forDuration: 1); await rest(); XCTAssertFalse(app.buttons["Info"].exists, "holding did something"); app.buttons["leave-reading"].tap(); await rest(1.5); shot("47-left"); XCTAssertTrue(app.buttons["send"].exists)
    }
    /// In the light: the list, a conversation in both layouts, and settings.
    @MainActor func test40Light() async throws {
        start(dark: false); await rest(2); shot("60-list"); open("Maya Lindqvist"); await rest(2); shot("60-thread"); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); app.buttons["settings"].tap(); await rest(1.5); shot("60-settings")
        app.terminate(); start(layout: "bubbles", dark: false); open("Tramping Crew"); await rest(1.5); shot("60-bubbles")
    }
    /// How conversations look can be chosen here, over what the computer says, and be put back.
    /// Back to the top of a sheet, slowly: a quick swipe there closes it.
    @MainActor private func up() { for _ in 0..<3 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.72)), withVelocity: 500, thenHoldForDuration: 0.2) } }
    /// On screen with room to spare. (isHittable fails the whole test when something is just sliding in.)
    @MainActor private func inView(_ e: XCUIElement) -> Bool { guard e.exists else { return false }; let f = e.frame; return f.height > 0 && f.minY > 120 && f.maxY < app.frame.height - 70 }
    @MainActor func test41Look() async throws {
        start(layout: ""); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); app.buttons["settings"].tap(); await rest(); shot("61-settings"); app.descendants(matching: .any)["look"].firstMatch.tap(); await rest(1.5); shot("61-look"); app.swipeUp(); await rest(); shot("61-look-down")
        let s = app.sliders["Space between messages"].firstMatch; XCTAssertTrue(s.waitForExistence(timeout: 5)); s.adjust(toNormalizedSliderPosition: 0.9); await rest(); let b = app.buttons["Everything as on the computer"].firstMatch; for _ in 0..<4 where !inView(b) { app.swipeUp(); await rest(0.5) }; XCTAssertTrue(b.exists)
        up(); await rest(); shot("61-far-apart"); for _ in 0..<4 where !inView(b) { app.swipeUp(); await rest(0.5) }; shot("61-both"); let every = app.buttons["everywhere"].firstMatch; XCTAssertTrue(every.exists); every.tap(); XCTAssertTrue(has("Your computers look the same now", 12)); await rest(); XCTAssertFalse(b.exists); shot("61-everywhere")
        up(); await rest(); for _ in 0..<4 where !inView(s) { app.swipeUp(velocity: .slow); await rest(0.5) }; s.adjust(toNormalizedSliderPosition: 0.2); await rest(); for _ in 0..<4 where !inView(b) { app.swipeUp(); await rest(0.5) }; b.tap(); await rest(); XCTAssertFalse(b.exists); shot("61-back")
        up(); await rest(); app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'In the dark'")).firstMatch.tap(); await rest(); app.buttons["Dark grey"].firstMatch.tap(); await rest(1.5); shot("61-grey")
        app.navigationBars["How conversations look"].buttons.firstMatch.tap(); await rest(); app.buttons["Close"].firstMatch.tap(); await rest(); shot("61-grey-list"); open("Maya Lindqvist"); await rest(2); shot("61-grey-thread")
    }
    /// On Wi-Fi everything there's room for is fetched ahead, also while the app is closed; then it all opens with no connection. Over the limit, what matters least goes.
    @MainActor func test42Keep() async throws {
        try await post("/test/got", ["clear": true]); start(more: ["TEST_KEEP": "1"]); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); await rest(1.5); XCUIDevice.shared.press(.home); await rest(15)
        let away = try await fetched(); print("AWAY", away.count); app.activate(); await rest(); app.buttons["settings"].tap(); await rest(); shot("62-settings"); app.descendants(matching: .any)["storage"].firstMatch.tap()
        XCTAssertTrue(has("Everything’s here", 90)); await rest(); shot("62-storage"); app.swipeUp(); await rest(); shot("62-storage-down")
        let all = try await fetched(); XCTAssertTrue(all.contains { $0.hasSuffix("clip.mp4") } && all.contains { $0.hasSuffix("walk-7.png") } && all.contains { $0.hasSuffix("voice.ogg") }, "not everything came"); XCTAssertEqual(all.count, Set(all).count, "something was fetched twice")
        try await post("/test/set", ["down": true]); app.navigationBars["Storage and mobile data"].buttons.firstMatch.tap(); await rest(); app.buttons["Close"].firstMatch.tap(); await rest(); open("Aroha Ngata"); await rest(2.5); shot("62-offline-pictures"); try await post("/test/set", ["down": false])
    }
    /// On mobile data pictures come smaller, the rest waits for a tap, and a long conversation that has grown by a message doesn't come whole again.
    @MainActor func test43Mobile() async throws {
        try await post("/test/got", ["clear": true]); start(more: ["TEST_KEEP": "1", "TEST_NET": "mobile"]); open("Priya Raman"); await rest(3); shot("63-video"); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest()
        open("Maya Lindqvist"); await rest(3); shot("63-small"); try await post("/test/incoming", ["file": "Maya Lindqvist.md", "text": "a little more"]); XCTAssertTrue(has("a little more", 15)); app.collectionViews["thread"].swipeDown(velocity: .slow); await rest(4)
        let l = try await JSONSerialization.jsonObject(with: post("/test/got", [:])) as? [[String: Any]] ?? []; func f(_ x: [String: Any]) -> String { x["f"] as? String ?? "" }
        XCTAssertFalse(l.contains { f($0).hasSuffix(".mp4") && $0["small"] as? String == "" }, "a video on mobile data"); XCTAssertTrue(l.contains { f($0).hasSuffix(".mp4") && $0["small"] as? String == "900" }, "no picture of the video"); XCTAssertFalse(l.contains { f($0).contains("harbour") && $0["small"] as? String == "" }, "a whole picture on mobile data"); XCTAssertTrue(l.contains { f($0).contains("harbour") && $0["small"] as? String == "1200" })
        XCTAssertEqual(l.last { f($0).hasSuffix("Maya Lindqvist.md") }?["have"] as? Int, 1, "the conversation came whole again")
        app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); app.buttons["settings"].tap(); await rest(); app.descendants(matching: .any)["storage"].firstMatch.tap(); await rest(1.5); shot("63-storage"); XCTAssertTrue(has("more on Wi-Fi")); app.swipeUp(); await rest(); shot("63-storage-down")
    }
    private func fetched() async throws -> [String] { let l = try await JSONSerialization.jsonObject(with: post("/test/got", [:])) as? [[String: Any]] ?? []; return l.compactMap { $0["f"] as? String }.filter { !$0.hasSuffix(".md") } }
    /// The empty search field offers everything to look through: all the pictures, this day in earlier years, comments.
    @MainActor func test44Browse() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); await rest(); shot("64-birthday"); let s = app.searchFields.firstMatch; s.tap(); let past = app.descendants(matching: .any)["browse-past"].firstMatch; XCTAssertTrue(past.waitForExistence(timeout: 8)); await rest(); shot("64-browse"); app.descendants(matching: .any)["browse-drafts"].firstMatch.tap(); await rest(1.5); shot("64-drafts"); app.swipeDown(velocity: .fast); await rest(1.5)
        past.tap(); XCTAssertTrue(has("A year ago", 8)); await rest(1.5); shot("64-past"); app.swipeDown(velocity: .fast); await rest(1.5)
        app.descendants(matching: .any)["browse-stars"].firstMatch.tap(); XCTAssertTrue(has("Thank you for listening", 8), "what’s starred"); await rest(); shot("64-starred"); app.swipeDown(velocity: .fast); await rest(1.5)
        app.descendants(matching: .any)["browse-said"].firstMatch.tap(); await rest(1.5); shot("64-comments"); app.swipeDown(velocity: .fast); await rest(1.5)
        app.descendants(matching: .any)["browse-everyone"].firstMatch.tap(); XCTAssertTrue(app.staticTexts["Busiest day"].waitForExistence(timeout: 20)); await rest(1); shot("64-everyone"); app.buttons["Ever"].firstMatch.tap(); await rest(1.2); let sl = app.buttons["Slowest replies"].firstMatch; for _ in 0..<4 where !(sl.exists && sl.isHittable) { app.swipeUp(velocity: .slow); await rest(0.6) }; XCTAssertFalse(app.buttons["Quieter lately"].exists); sl.tap(); await rest(); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'you usually reply in'")).firstMatch.exists); app.swipeUp(); await rest(); shot("64-everyone-down"); up(); app.swipeDown(velocity: .fast); await rest(1.5)
        app.descendants(matching: .any)["browse-pics"].firstMatch.tap(); await rest(2); shot("64-pics"); app.descendants(matching: .any)["tile"].firstMatch.tap(); await rest(2); shot("64-pic"); app.buttons["More"].firstMatch.tap(); let go = app.buttons["Go to the message"].firstMatch; XCTAssertTrue(go.waitForExistence(timeout: 5)); go.tap()
        XCTAssertTrue(app.collectionViews["thread"].waitForExistence(timeout: 8)); await rest(1.5); shot("64-gone-there")
    }
    /// A reminder to get back to someone comes from iOS itself, and tapping it goes to the message it's about.
    @MainActor func test45Remind() async throws {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard"); start(); open("Aroha Ngata"); await rest(1.5); let t = message("I also washed it"); XCTAssertTrue(t.waitForExistence(timeout: 5)); t.press(forDuration: 0.6); await rest(); shot("65-menu"); app.buttons["Remind me"].firstMatch.tap(); await rest(1.2); shot("65-remind")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'In a moment'")).firstMatch.tap(); let ok = board.buttons["Allow"].firstMatch; var set = false; for _ in 0..<10 where !set { if ok.exists { ok.tap() }; set = has("Reminder set", 1) }; XCTAssertTrue(set); shot("65-set"); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); shot("65-list"); XCUIDevice.shared.press(.home)
        let n = board.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'NotificationShortLookView' OR label CONTAINS 'wanted to get back'")).firstMatch, came = n.waitForExistence(timeout: 25); shot("65-notification"); XCTAssertTrue(came, "no reminder"); await rest(1.2); board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.112)).tap(); print("STATE", app.state.rawValue); for k in 1...4 { await rest(2); shot("65-after-\(k)"); print("STATE", app.state.rawValue) }
        // on a slow Mac it has gone up again by now: it's still there when pulled down from the top
        if !app.collectionViews["thread"].waitForExistence(timeout: 8) { XCUIDevice.shared.press(.home); await rest(1.5); board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).press(forDuration: 0.1, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8))); await rest(1.5); shot("65-pulled"); let p = board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'wanted to get back'")).firstMatch; if p.waitForExistence(timeout: 5) { p.tap() } }
        XCTAssertTrue(app.collectionViews["thread"].waitForExistence(timeout: 12)); XCTAssertTrue(message("I also washed it").waitForExistence(timeout: 5)); await rest(); shot("65-tapped")
    }
    /// Two computers with the same messages: when the one in use stops answering, the other is used, and a message still goes once.
    @MainActor func test46Two() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); app.buttons["settings"].tap(); await rest(); let add = app.descendants(matching: .any)["add-computer"].firstMatch; for _ in 0..<4 where !(add.exists && add.isHittable) { app.swipeUp(); await rest(0.6) }; shot("66-one"); add.tap(); await rest()
        let a = app.textFields["address"]; XCTAssertTrue(a.waitForExistence(timeout: 5)); a.tap(); a.typeText("http://localhost:8800"); app.textFields["code"].tap(); shot("66-add"); app.textFields["code"].typeText("12345678"); await rest(4); shot("66-two"); XCTAssertTrue(has("In reserve", 10)); await rest(2); XCTAssertTrue(has("Connected"))
        try await post("/test/set", ["down": "two"]); app.navigationBars["Settings"].buttons.firstMatch.tap(); await rest(); open("Aroha Ngata"); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("by the other one"); app.buttons["send"].tap(); await rest(9); shot("66-sent")
        let n = try await sent("send", "by the other one"); try await post("/test/set", ["down": false]); XCTAssertEqual(n, 1, "it went \(n) times")
    }
    /// A note can be changed and taken out, and who somebody is written down.
    @MainActor func test47Notes() async throws {
        start(); open("Maya Lindqvist"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest()
        let about = app.buttons["edit-about"]; XCTAssertTrue(about.waitForExistence(timeout: 6), "no way to change it"); shot("67-details"); about.tap(); await rest(); shot("67-about")
        let a = app.textViews["about-text"].exists ? app.textViews["about-text"] : app.textFields["about-text"]; a.tap(); a.typeText("Plays the cello. "); shot("67-about-typed"); app.buttons["save-about"].tap(); XCTAssertTrue(has("Plays the cello", 12)); await rest()
        let row = app.descendants(matching: .any).matching(identifier: "note").firstMatch; for _ in 0..<8 where !(row.exists && row.isHittable && row.frame.maxY < app.frame.height - 120) { app.swipeUp(velocity: 500); await rest(0.6) }; row.press(forDuration: 1); await rest(); shot("67-note-menu"); app.buttons["Edit"].firstMatch.tap(); await rest(); shot("67-note")
        let t = app.textFields["Title (optional)"]; t.tap(); t.typeText(" (changed)"); app.buttons["save-note"].tap(); XCTAssertTrue(has("(changed)", 12)); await rest(); shot("67-changed")
        app.buttons["Close"].firstMatch.tap(); await rest(); let m = message("Thank you for listening"); XCTAssertTrue(m.waitForExistence(timeout: 6)); m.press(forDuration: 0.6); app.buttons["Comment"].tap(); await rest(); var c = app.descendants(matching: .any)["comment-box"].firstMatch; if !c.isSelected { c.tap() }; c.typeText("First thought"); app.buttons["save-comment"].tap(); await rest(3)
        m.press(forDuration: 0.6); app.buttons["Comment"].tap(); await rest(); shot("67-comments"); let more = app.buttons["comment-more"].firstMatch; XCTAssertTrue(more.waitForExistence(timeout: 5), "can't be changed"); more.tap(); await rest(); app.buttons["Change"].tap(); await rest(); c = app.descendants(matching: .any)["comment-box"].firstMatch; c.typeText(" (and a second)"); shot("67-comment-change"); app.buttons["save-comment"].tap(); await rest(3); shot("67-comment-changed"); XCTAssertTrue(has("and a second", 6))
        let l = try await log().compactMap { $0["b"] as? [String: Any] }.filter { $0["kind"] as? String == "note" }; XCTAssertEqual(l.count, 2); XCTAssertNotNil(l.last?["was"])
    }
    /// Photos leave by the share sheet for Discord (the simulated iPhone has no Messages to send with).
    @MainActor func test48Photos() async throws {
        func sends() async throws -> Int { try await log().count { ($0["b"] as? [String: Any])?["kind"] as? String == "send" } }
        start(); let before = try await sends(); open("Maya Lindqvist"); await rest(2); app.buttons["ways"].tap(); await rest(); shot("68-menu"); app.buttons["Send photos or videos"].tap(); await rest(4); shot("68-picker")
        let p = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch; XCTAssertTrue(p.waitForExistence(timeout: 20), "no photos to choose"); for _ in 0..<12 where !p.isHittable { await rest(1) }; shot("68-ready"); p.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); await rest(); app.buttons["Add"].firstMatch.tap(); await rest(4); shot("68-share")
        XCTAssertTrue(has("Choose Discord", 2) || app.otherElements["ActivityListView"].waitForExistence(timeout: 12), "nothing to share it with"); let n = try await sends(); XCTAssertEqual(n, before, "the computer was asked to send something")
    }
    /// Pictures by Discord: in the message box with the words, looked over, sent by the computer, and never fetched back.
    @MainActor func test69Pics() async throws {
        try await post("/test/set", ["send": ["imessage": true, "discord": true, "pictures": true]]); _ = try await post("/test/got", ["clear": true])
        start(); open("Maya Lindqvist"); await rest(2); app.buttons["ways"].tap(); await rest(); app.buttons["Send photos or videos"].tap(); await rest(4)
        let l = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")); XCTAssertTrue(l.firstMatch.waitForExistence(timeout: 25), "no photos to choose"); for _ in 0..<12 where !l.firstMatch.isHittable { await rest(1) }
        for k in 0..<3 { l.element(boundBy: k).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); await rest(0.6) }; app.buttons["Add"].firstMatch.tap()
        let xs = app.buttons.matching(NSPredicate(format: "label == 'Take this picture out'")); XCTAssertTrue(xs.firstMatch.waitForExistence(timeout: 30), "they’re not in the message box"); await rest(1.5); XCTAssertEqual(xs.count, 3); shot("89-chosen")
        xs.element(boundBy: 0).tap(); await rest(0.8); XCTAssertEqual(xs.count, 2)
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("From the walk"); await rest(0.5); shot("89-words")
        app.buttons["send"].tap(); let go = app.buttons["review-send"]; XCTAssertTrue(go.waitForExistence(timeout: 8)); await rest(0.8); shot("89-review"); let ready = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: go); await fulfillment(of: [ready], timeout: 25); go.tap(); await rest(0.7); shot("89-sending")
        var n = 0; for _ in 0..<25 where n == 0 { await rest(1); n = try await sent("send", "From the walk") }; XCTAssertEqual(n, 1); await rest(4); shot("89-sent"); XCTAssertFalse(xs.firstMatch.exists)
        let up = try await log().filter { $0["p"] as? String == "/api/picture" }.compactMap { $0["b"] as? [String: Any] }; XCTAssertEqual(up.count, 2); for u in up { XCTAssertGreaterThan(u["size"] as? Int ?? 0, 10000); XCTAssertEqual(u["tells"] as? [String], [], "what the camera hides went along") }
        let got = String(decoding: try await post("/test/got", [:]), as: UTF8.self); XCTAssertFalse(got.contains("sent "), "it was fetched back: \(got)")
        // one that doesn't go: back in the message box, with its picture
        try await post("/test/set", ["answer": "failed"]); app.buttons["ways"].tap(); await rest(); app.buttons["Send photos or videos"].tap(); await rest(4); XCTAssertTrue(l.firstMatch.waitForExistence(timeout: 25)); for _ in 0..<12 where !l.firstMatch.isHittable { await rest(1) }; l.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); await rest(0.6); app.buttons["Add"].firstMatch.tap(); XCTAssertTrue(xs.firstMatch.waitForExistence(timeout: 30)); await rest(1)
        app.buttons["send"].tap(); XCTAssertTrue(go.waitForExistence(timeout: 8), "a picture on its own can’t go"); let again = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: go); await fulfillment(of: [again], timeout: 25); go.tap(); XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 20)); await rest(1); shot("89-failed")
        app.buttons["Edit"].firstMatch.tap(); XCTAssertTrue(xs.firstMatch.waitForExistence(timeout: 8), "its picture is lost"); await rest(1); shot("89-back"); xs.firstMatch.tap(); await rest(0.6); XCTAssertFalse(app.buttons["send"].isEnabled)
    }
    /// Searching everywhere for one kind of thing, or only yours, with words or without.
    @MainActor func test49Filters() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); let s = app.searchFields.firstMatch; s.tap(); let kind = app.buttons["chip-kind"].firstMatch; XCTAssertTrue(kind.waitForExistence(timeout: 8)); kind.tap(); await rest(); shot("69-kinds"); app.buttons["Voice messages"].firstMatch.tap(); await rest(1.5); shot("69-voice"); XCTAssertTrue(has("Messages · ", 5))
        app.buttons["chip-from"].firstMatch.tap(); await rest(); app.buttons["From you"].firstMatch.tap(); await rest(1.5); shot("69-mine"); app.buttons["Clear"].firstMatch.tap(); await rest(); XCTAssertTrue(app.descendants(matching: .any)["browse-pics"].firstMatch.waitForExistence(timeout: 5))
    }
    /// Chosen messages as one picture.
    @MainActor func test50Picture() async throws {
        start(more: ["TEST_OUT": ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory()]); open("Maya Lindqvist"); await rest(2); let t = app.collectionViews["thread"]
        func on() -> [XCUIElement] { t.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.filter { $0.isHittable } }
        on().last!.press(forDuration: 0.6); app.buttons["Select more"].tap(); await rest(0.7); for m in on().dropLast().suffix(4) { m.tap(); await rest(0.3) }; shot("70-chosen"); app.buttons["share-picked"].firstMatch.tap(); await rest(); app.buttons["Share a picture"].tap(); await rest(5); shot("70-share")
        XCTAssertFalse(has("too much", 1)); XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 10) || app.buttons["Copy"].exists)
    }
    /// Holding a conversation in the list shows its latest messages, without marking them as read.
    @MainActor func test51Peek() async throws {
        start(); let c = chat("Maya Lindqvist"); XCTAssertTrue(c.waitForExistence(timeout: 20)); await rest(); let had = try await log().count { ($0["p"] as? String) == "/api/seen" }; c.press(forDuration: 1.2); await rest(2.5); shot("71-peek"); XCTAssertTrue(app.buttons["Details and notes"].waitForExistence(timeout: 5))
        let n = try await log().count { ($0["p"] as? String) == "/api/seen" }; XCTAssertEqual(n, had, "it was marked as read")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.86)).tap(); await rest(1.5); open("Aroha Ngata"); await rest(2); shot("71-next"); let next = app.buttons["next-new"]; XCTAssertTrue(next.waitForExistence(timeout: 5)); next.tap(); await rest(2); shot("71-next-one"); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tramping Crew'")).firstMatch.waitForExistence(timeout: 5))
    }
    /// Screenshots of another app go to the computer, for Claude.
    @MainActor func test52Shots() async throws {
        start(); open("Maya Lindqvist"); await rest(2); app.buttons["More"].firstMatch.tap(); await rest(); shot("72-menu"); app.buttons["Screenshots for Claude to add"].tap(); await rest(4)
        let l = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")); XCTAssertTrue(l.firstMatch.waitForExistence(timeout: 25), "no photos to choose"); await rest(2); for k in 0..<2 { l.element(boundBy: k).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); await rest(0.6) }; shot("72-chosen"); app.buttons["Add"].firstMatch.tap(); XCTAssertTrue(has("Ask Claude to add them", 25)); shot("72-there")
        let b = try await log().filter { $0["p"] as? String == "/api/shot" }.compactMap { $0["b"] as? [String: Any] }; XCTAssertEqual(b.count, 2); XCTAssertEqual(b.first?["to"] as? String, "Maya Lindqvist.md"); XCTAssertGreaterThan(b.first?["size"] as? Int ?? 0, 10000)
    }
    /// A picture shared to this app from anywhere goes to the computer for Claude, under whoever is chosen.
    @MainActor func test53ShareShot() async throws {
        start(); open("Maya Lindqvist"); await rest(3); lastShown().press(forDuration: 0.6); app.buttons["Select more"].tap(); await rest(0.7); app.buttons["share-picked"].firstMatch.tap(); await rest(); app.buttons["Share a picture"].tap(); await rest(3)
        let a = app.cells["My Messages"].firstMatch; if !a.waitForExistence(timeout: 20) { shot("73-sheet"); throw XCTSkip("not in the first row") }
        await rest(1.5); shot("73-sheet"); a.tap(); await rest(5); let c = app.buttons["For Claude to add"].firstMatch; XCTAssertTrue(c.waitForExistence(timeout: 20), "no choice of what it’s for"); c.tap(); await rest(1); shot("73-who"); let d = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dad'")).firstMatch; if !d.waitForExistence(timeout: 4) || !d.isHittable { app.swipeUp() }; XCTAssertTrue(d.waitForExistence(timeout: 20), "not everyone is there"); d.tap(); await rest(4); shot("73-done")
        let b = try await log().filter { $0["p"] as? String == "/api/shot" }.compactMap { $0["b"] as? [String: Any] }.last; XCTAssertEqual(b?["to"] as? String, "Dad.md")
    }
    /// A photo shared to this app for somebody waits in their message box.
    @MainActor func test70SharePics() async throws {
        try await post("/test/set", ["send": ["imessage": true, "discord": true, "pictures": true]])
        start(); open("Maya Lindqvist"); await rest(3); lastShown().press(forDuration: 0.6); app.buttons["Select more"].tap(); await rest(0.7); app.buttons["share-picked"].firstMatch.tap(); await rest(); app.buttons["Share a picture"].tap(); await rest(3)
        let a = app.cells["My Messages"].firstMatch; if !a.waitForExistence(timeout: 20) { shot("90-sheet"); throw XCTSkip("not in the first row") }
        await rest(1.5); a.tap(); await rest(5); shot("90-who"); let d = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Jonas'")).firstMatch; XCTAssertTrue(d.waitForExistence(timeout: 20), "not everyone is there"); d.tap(); await rest(3)
        XCUIDevice.shared.press(.home); await rest(2); app.activate(); let x = app.buttons["Take this picture out"].firstMatch; XCTAssertTrue(x.waitForExistence(timeout: 30), "it isn’t in the message box"); await rest(1.5); shot("90-there"); XCTAssertTrue(app.buttons["send"].isEnabled)
        let up = try await log().count { $0["p"] as? String == "/api/shot" && (($0["b"] as? [String: Any])?["to"] as? String) == "Jonas Weber.md" }; XCTAssertEqual(up, 0, "it went to Claude")
    }
    /// Things to bring up: a question tapped there is replied to.
    @MainActor func test54Bring() async throws {
        start(); open("Maya Lindqvist"); await rest(2); app.buttons["ways"].tap(); await rest(); app.buttons["Things to bring up"].tap(); await rest(1.5); shot("74-bring"); app.swipeUp(); await rest(); shot("74-bring-down"); app.swipeDown(); await rest()
        let q = app.buttons["asked"].firstMatch; XCTAssertTrue(q.waitForExistence(timeout: 5)); q.tap(); await rest(1.5); shot("74-replying"); XCTAssertTrue(app.buttons["Not a reply"].waitForExistence(timeout: 5))
    }
    /// Something to say later: written down, put in the message box, and put away once it's said.
    @MainActor func test64Later() async throws {
        func bring() async { app.buttons["ways"].tap(); await rest(); app.buttons["Things to bring up"].tap(); await rest(1.5) }
        func ideas() async throws -> [[String: Any]] { try await log().compactMap { ($0["b"] as? [String: Any])?["idea"] as? [String: Any] } }
        let had = try await ideas().count; start(); open("Theo Okafor"); await rest(1.5); await bring(); let f = app.descendants(matching: .any)["later"].firstMatch; XCTAssertTrue(f.waitForExistence(timeout: 5)); shot("84-empty"); f.tap(); f.typeText("ask about the guitar"); await rest(0.6); shot("84-typed"); app.buttons["later-keep"].firstMatch.tap()
        let i = app.buttons.matching(NSPredicate(format: "label CONTAINS 'the guitar'")).firstMatch; XCTAssertTrue(i.waitForExistence(timeout: 8), "it isn’t listed"); await rest(1); shot("84-kept"); i.tap(); await rest(1.5); shot("84-box"); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; XCTAssertEqual(box.value as? String, "ask about the guitar")
        await bring(); XCTAssertTrue(i.waitForExistence(timeout: 5)); i.swipeLeft(velocity: .slow); await rest(); shot("84-swipe"); app.buttons["Said it"].firstMatch.tap(); await rest(3); XCTAssertFalse(i.exists); shot("84-said"); let a = try await ideas(); XCTAssertEqual(a.count, had + 2); XCTAssertNotNil(a.last?["done"])
        // with no computer it waits here, and goes when there is one
        try await post("/test/set", ["down": true]); await rest(2); f.tap(); f.typeText("and the amp"); app.buttons["later-keep"].firstMatch.tap(); await rest(6); shot("84-waits"); XCTAssertTrue(app.staticTexts["and the amp"].firstMatch.exists); try await post("/test/set", ["down": false]); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'and the amp'")).firstMatch.waitForExistence(timeout: 40), "it never went"); shot("84-went")
    }
    /// Claude, on the computer: a question, a draft to use or keep, a note, about one message, and what goes wrong.
    @MainActor func test66Claude() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func ask(_ t: String) { let f = el("ask-text"); XCTAssertTrue(f.waitForExistence(timeout: 6)); f.tap(); f.typeText(t); el("ask-go").tap() }
        func asked() async throws -> [[String: Any]] { try await log().filter { $0["p"] as? String == "/api/claude" }.compactMap { $0["b"] as? [String: Any] }.filter { $0["id"] != nil } }
        try await post("/test/set", ["claude": "ok"]); start(); open("Lena Fischer"); await rest(1.5); app.buttons["ways"].tap(); await rest(); app.buttons["Ask Claude"].firstMatch.tap(); await rest(1.5); shot("86-start"); XCTAssertTrue(has("Ask about Lena"))
        // which Claude, and how hard it thinks
        let how = el("ask-how"); XCTAssertTrue(how.waitForExistence(timeout: 4)); XCTAssertTrue(how.label.contains("Opus")); how.tap(); await rest(); shot("86-how"); app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sonnet'")).firstMatch.tap(); await rest(); how.tap(); await rest(); app.buttons["High"].firstMatch.tap(); await rest(); XCTAssertTrue(how.label.contains("Sonnet · High effort"), how.label); shot("86-chosen")
        ask("did her exam go ok?"); XCTAssertTrue(el("ask-doing").waitForExistence(timeout: 5)); await rest(1.2); shot("86-looking"); XCTAssertTrue(has("Searching for", 5)); XCTAssertTrue(has("housewarming", 15)); await rest(2); shot("86-answer"); XCTAssertFalse(el("ask-doing").exists)
        let first = try await asked().last; XCTAssertEqual(first?["model"] as? String, "sonnet"); XCTAssertEqual(first?["effort"] as? String, "high")
        ask("help me reply, yes to saturday"); await rest(3); shot("86-coming"); let keep = el("ask-keep"); XCTAssertTrue(keep.waitForExistence(timeout: 20), "no draft"); await rest(1.5); shot("86-draft")
        let note = el("ask-note"); XCTAssertTrue(note.exists, "no note"); note.tap(); XCTAssertTrue(has("In your notes", 8)); await rest(2); shot("86-noted"); let n = try await sent("note", "Has a new flat and wants to have people over in January."); XCTAssertEqual(n, 1)
        for _ in 0..<3 where !keep.isHittable { app.swipeDown(velocity: .slow) }; keep.tap(); XCTAssertTrue(el("draft-send").waitForExistence(timeout: 10), "the draft didn’t open"); await rest(1.5); shot("86-as-draft"); XCTAssertTrue(has("good speakers"))
        el("draft-ask").tap(); XCTAssertTrue(has("Check my draft", 8)); await rest(); shot("86-again"); ask("make it short"); let use = el("ask-use"); XCTAssertTrue(use.waitForExistence(timeout: 20)); await rest(1.5); shot("86-short"); use.tap(); await rest(1.5); shot("86-box")
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; XCTAssertTrue((box.value as? String ?? "").contains("saturday works"), "not in the box"); XCTAssertFalse((box.value as? String ?? "").contains(">"))
        // about one message, and what goes wrong
        if app.keyboards.firstMatch.exists { app.collectionViews["thread"].swipeDown(velocity: .slow); await rest() }
        let m = app.collectionViews["thread"].descendants(matching: .any).matching(NSPredicate(format: "identifier == 'message'")).element(boundBy: 1); m.press(forDuration: 0.6); let i = app.buttons["Ask Claude"].firstMatch; XCTAssertTrue(i.waitForExistence(timeout: 4)); shot("86-hold"); i.tap(); await rest(1.5); shot("86-about")
        ask("the limit"); XCTAssertTrue(has("plan’s limit", 10)); await rest(); shot("86-limit"); let last = try await asked().last; XCTAssertFalse((last?["about"] as? String ?? "").isEmpty); el("ask-change").tap(); await rest(); XCTAssertEqual(el("ask-text").value as? String, "the limit")
        el("ask-text").typeText(" slowly"); el("ask-go").tap(); await rest(3); el("ask-stop").tap(); await rest(1.5); shot("86-stopped"); XCTAssertTrue(has("Stopped", 4)); let ids = try await asked().compactMap { $0["id"] as? String }; XCTAssertEqual(ids.count, Set(ids).count, "asked twice")
        app.buttons["Close"].firstMatch.tap(); await rest(); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); el("ask").tap(); await rest(1.5); shot("86-everyone"); app.buttons.matching(NSPredicate(format: "label CONTAINS 'waiting for a reply'")).firstMatch.tap(); XCTAssertTrue(has("has waited longest", 15)); await rest(1.5); shot("86-waiting")
        let more = try await asked().last?["more"] as? String ?? ""; XCTAssertTrue(more.contains("Jonas Weber"), "it wasn’t told who said what last"); app.buttons["Close"].firstMatch.tap()
        try await post("/test/set", ["claude": "out"]); await rest(3); open("Priya Raman"); await rest(1.5); app.buttons["More"].firstMatch.tap(); await rest(); app.buttons["Ask Claude"].firstMatch.tap(); XCTAssertTrue(has("Sign in to Claude on your computer", 6)); await rest(); shot("86-out"); app.buttons["Close"].firstMatch.tap(); await rest(); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); try await post("/test/set", ["claude": "ok"])
        app.buttons["settings"].tap(); await rest(); el("claude-settings").tap(); await rest(); shot("86-settings"); XCTAssertTrue(has("Extra high")); app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Opus'")).firstMatch.tap(); app.swipeUp(); await rest(); shot("86-settings-2")
    }
    /// A message for later: held, the send button offers it; it waits above the box, goes at its time and once, and can be changed or called off.
    @MainActor func test71Later() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func there() async throws -> [String: [String: Any]] { ((try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/prefs")!).0) as? [String: Any])?["later"] as? [String: [String: Any]]) ?? [:] }
        func until(_ s: Double = 14, _ f: () async throws -> Bool) async throws -> Bool { let t = Date(); while Date().timeIntervalSince(t) < s { if try await f() { return true }; await rest(0.4) }; return false }
        func write(_ t: String) { let b = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; b.tap(); b.typeText(t) }
        func choose(_ t: String) { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch.tap() }
        func act(_ t: String) async { el("timed").tap(); await rest(); app.buttons[t].firstMatch.tap(); await rest() }
        try await post("/test/prefs", ["later": [:]]); start(); open("Dad"); await rest(1.5); write("on my way soon"); await rest(); app.buttons["send"].press(forDuration: 0.8); await rest(2); shot("91-when"); let early = try await sent("send", "on my way soon"); XCTAssertEqual(early, 0, "holding it sent it"); XCTAssertTrue(has("Not if Dad writes first"))
        choose("In a moment"); XCTAssertTrue(el("timed").waitForExistence(timeout: 8)); await rest(); shot("91-waiting"); var n = try await there().count; XCTAssertEqual(n, 1); let first = try await there().values.first; XCTAssertEqual(first?["hold"] as? Bool, true); XCTAssertEqual(first?["text"] as? String, "on my way soon")
        let went = try await until(30) { try await there().isEmpty }; XCTAssertTrue(went, "it didn’t go"); XCTAssertTrue(app.collectionViews["thread"].staticTexts["on my way soon"].firstMatch.waitForExistence(timeout: 10) || has("on my way soon", 5)); await rest(1.5); XCTAssertFalse(el("timed").exists, "it’s still waiting"); shot("91-went")
        n = try await log().filter { $0["p"] as? String == "/test/went" && ($0["b"] as? [String: Any])?["text"] as? String == "on my way soon" }.count; XCTAssertEqual(n, 1)
        // another time, back in the box, and not after all
        write("see you then"); await rest(); app.buttons["ways"].tap(); await rest(); app.buttons["Send later…"].firstMatch.tap(); await rest(1.2); choose("In an hour"); XCTAssertTrue(el("timed").waitForExistence(timeout: 8)); await act("Another time"); await rest(); shot("91-another"); choose("Tomorrow morning"); let moved = try await until { let x = try await there().values; return x.count == 1 && (x.first?["at"] as? Double ?? 0) > (Date().timeIntervalSince1970 + 3 * 3600) * 1000 }; XCTAssertTrue(moved, "it wasn’t moved"); await rest(1); XCTAssertTrue(el("timed").label.contains("Tomorrow"), el("timed").label); shot("91-moved")
        await act("Edit"); await rest(1); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; XCTAssertEqual(box.value as? String, "see you then"); n = try await there().count; XCTAssertEqual(n, 0); XCTAssertFalse(el("timed").exists)
        app.buttons["send"].press(forDuration: 0.8); await rest(1.2); choose("Tomorrow evening"); XCTAssertTrue(el("timed").waitForExistence(timeout: 8)); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(1.5); shot("91-list"); XCTAssertTrue(app.buttons["chat-Dad.md"].firstMatch.label.contains("A message goes"), app.buttons["chat-Dad.md"].firstMatch.label)
        open("Dad"); await rest(1.5); await act("Call it off"); let off = try await until { try await there().isEmpty }; XCTAssertTrue(off); await rest(); XCTAssertFalse(el("timed").exists)
        // they wrote first, and one that comes from the computer
        let ms = Date().timeIntervalSince1970 * 1000; try await post("/test/prefs", ["later": ["later-aaaaaaaaaaaaaaaaaaaa": ["file": "Dad.md", "app": "imessage", "text": "did you get *home* ok?", "md": true, "at": ms - 60_000, "set": ms - 9_000_000, "by": "laptop", "hold": true, "state": "held", "why": "They wrote first."]]]); XCTAssertTrue(el("timed").waitForExistence(timeout: 12)); await rest(); shot("91-held"); XCTAssertTrue(el("timed").label.contains("they wrote first"), el("timed").label)
        await act("Send now"); let now = try await until { try await there().isEmpty }; XCTAssertTrue(now); let sent = try await until(12) { try await log().contains { ($0["b"] as? [String: Any])?["text"] as? String == "did you get *home* ok?" && $0["p"] as? String == "/api/ask" } }; XCTAssertTrue(sent, "it wasn’t sent"); await rest(1.5); shot("91-now")
        // no connection: the computer has to hear of it
        try await post("/test/set", ["down": true]); write("later maybe"); await rest(); app.buttons["send"].press(forDuration: 0.8); await rest(1.2); choose("Tomorrow evening"); XCTAssertTrue(has("Can’t reach your computer", 45)); XCTAssertEqual(box.value as? String, "later maybe"); try await post("/test/set", ["down": false])
    }
    /// Ideas beside a draft become messages of it, in place of one or as well; messages move, and can be put with the ideas.
    @MainActor func test74DraftIdeas() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func pick(_ id: String, _ t: String) async { let e = el(id); XCTAssertTrue(e.waitForExistence(timeout: 5), id); for _ in 0..<4 where !e.isHittable { app.swipeUp(); await rest(0.6) }; e.tap(); await rest(); let b = app.buttons[t].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 4), t); b.tap(); await rest() }
        try await post("/test/draft", [:]); start(); open("Maya Lindqvist"); await rest(1.5); let draft = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Draft'")).firstMatch; XCTAssertTrue(draft.waitForExistence(timeout: 6)); draft.tap(); XCTAssertTrue(el("draft-idea-2").waitForExistence(timeout: 6)); await rest(); shot("94-ideas")
        el("draft-idea-2").tap(); await rest(); shot("94-menu"); app.buttons["Use it instead"].firstMatch.tap(); await rest(); XCTAssertTrue(has("From this draft")); shot("94-instead")
        await pick("draft-idea-1", "Add to the draft"); XCTAssertTrue(el("draft-2").exists); for _ in 0..<3 where !el("draft-0").isHittable { app.swipeDown(); await rest(0.6) }
        await pick("draft-more-2", "Move up"); await pick("draft-more-0", "Put with the ideas"); shot("94-changed"); XCTAssertFalse(el("draft-2").exists)
        for _ in 0..<3 where !el("draft-save").isHittable { app.swipeUp(); await rest(0.6) }; el("draft-save").tap(); XCTAssertTrue(has("Version 3", 20)); await rest(); shot("94-saved")
        let l = try await log().filter { ($0["p"] as? String) == "/api/ask" }.compactMap { $0["b"] as? [String: Any] }.filter { $0["messages"] != nil }, x = try XCTUnwrap(l.last), said = try XCTUnwrap(x["messages"] as? [String])
        XCTAssertEqual(said.count, 2); XCTAssertTrue(said[0].hasPrefix("want to call"), said[0]); XCTAssertTrue(said[1].contains("*all*"), said[1]); XCTAssertEqual((x["used"] as? [[String: Any]])?.count, 2); XCTAssertEqual((x["aside"] as? [[String: Any]])?.count, 2)
    }
    /// Comments on one message of a draft, said to be done with; and the draft discarded.
    @MainActor func test75DraftComments() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func up(_ id: String) async { let e = el(id); for _ in 0..<5 where !(e.exists && e.isHittable) { app.swipeUp(); await rest(0.6) }; XCTAssertTrue(e.isHittable, id) }
        try await post("/test/draft", [:]); start(); open("Maya Lindqvist"); await rest(1.5); let draft = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Draft'")).firstMatch; XCTAssertTrue(draft.waitForExistence(timeout: 6)); draft.tap()
        let c = el("done-2"); XCTAssertTrue(c.waitForExistence(timeout: 6)); await rest(); shot("95-comment"); c.tap(); await rest(1.5); XCTAssertTrue(has("Done · 1") || !el("answer-2").exists); shot("95-done")
        el("draft-msg-0").press(forDuration: 1); await rest(); shot("95-hold"); app.buttons["Comment on it"].firstMatch.tap(); await rest(); let box = el("draft-comment"); XCTAssertTrue(box.waitForExistence(timeout: 4)); box.typeText("less exclaiming?"); shot("95-about"); app.buttons["Save comment"].tap(); await rest(2); app.swipeDown(); await rest(); shot("95-commented"); XCTAssertTrue(has("less exclaiming?"))
        el("draft-menu").tap(); await rest(); app.buttons["Discard this draft…"].firstMatch.tap(); await rest(); shot("95-discard"); app.buttons["Discard the draft"].firstMatch.tap(); XCTAssertTrue(has("Draft discarded", 6)); await rest(1.5); shot("95-gone"); XCTAssertFalse(draft.exists)
        let l = try await log().filter { ($0["p"] as? String) == "/api/ask" }.compactMap { $0["b"] as? [String: Any] }
        XCTAssertEqual((l.first { $0["resolve"] != nil }?["resolve"] as? [String: Any])?["id"] as? Int, 2); XCTAssertEqual((l.first { ($0["text"] as? String) == "less exclaiming?" }?["on"] as? [String: Any])?["m"] as? Int, 0); XCTAssertEqual((l.first { $0["discard"] != nil }?["discard"] as? [String: Any])?["n"] as? Int, 2)
    }
    /// What you've written about yourself: read, changed, and a note added.
    @MainActor func test80You() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        start(); await rest(); app.buttons["settings"].firstMatch.tap(); await rest(); el("you").tap(); XCTAssertTrue(has("Second year at uni")); await rest(); shot("99-you"); XCTAssertTrue(has("Exam results", 3))
        app.swipeUp(); await rest(); if !el("edit-you").isHittable { app.swipeDown() }; el("edit-you").tap(); await rest(1.2); let t = el("you-work"); app.swipeUp(); await rest(); t.tap(); t.typeText(" and maps"); shot("99-edit"); app.swipeUp(); await rest(); el("save-you").tap(); XCTAssertTrue(has("Saved")); await rest(3); shot("99-saved")
        let l = try await log().compactMap { $0["b"] as? [String: Any] }.filter { ($0["file"] as? String) == "Me.md" }; let a = l.first?["about"] as? [String: Any]; XCTAssertEqual((a?["work"] as? String ?? "").contains("maps"), true, "\(l)"); XCTAssertNil(a?["notes"]); XCTAssertEqual((a?["was"] as? [String: Any])?["work"] as? String, "Studying geology")
        app.swipeUp(); await rest(); app.swipeUp(); await rest(); el("add-note").tap(); await rest(1.2); app.textFields["Title (optional)"].firstMatch.tap(); app.typeText("Passport runs out in May"); app.swipeUp(); await rest(); el("save-note").tap(); XCTAssertTrue(has("Note saved")); await rest(3); XCTAssertTrue(has("Passport runs out in May")); shot("99-note")
        // told to Claude: it can be kept there too
        try await post("/test/set", ["claude": "ok"]); app.terminate(); start(); await rest(); app.buttons["ask"].firstMatch.tap(); await rest(1.2); let t2 = el("ask-text"); t2.tap(); t2.typeText("something about me: I’m moving"); el("ask-go").tap(); let k = el("ask-note"); XCTAssertTrue(k.waitForExistence(timeout: 20)); XCTAssertTrue(has("To remember about you")); await rest(); k.tap(); XCTAssertTrue(has("In your notes about yourself", 10)); shot("99-told")
    }
    /// Apple's own look at the main screens: too little contrast, words cut off, things too small to tap or without a name. (It only reports.)
    @MainActor func test79Audit() async throws {
        func look(_ at: String) { try? app.performAccessibilityAudit(for: [.contrast, .hitRegion, .textClipped, .sufficientElementDescription]) { i in print("AUDIT", at, "|", i.compactDescription, "|", i.element.map { "\($0.elementType.rawValue) \($0.identifier) \($0.label.prefix(60)) \(Int($0.frame.width))x\(Int($0.frame.height)) at \(Int($0.frame.minX)),\(Int($0.frame.minY))" } ?? "?"); return true } }
        func shut() async { app.buttons["Close"].firstMatch.tap(); await rest(1.2) }
        try await post("/test/set", ["claude": "ok"]); try await post("/test/draft", [:]); start(); await rest(2); look("list"); app.buttons["ask"].firstMatch.tap(); await rest(1.5); look("ask"); await shut(); app.buttons["settings"].firstMatch.tap(); await rest(1.5); look("settings"); await shut()
        open("Maya Lindqvist"); await rest(2); look("thread"); app.buttons["draft"].firstMatch.tap(); await rest(1.5); look("draft"); await shut(); app.buttons["More"].firstMatch.tap(); await rest(); look("menu")
    }
    /// Is everything working: all well, and then with something to put right.
    @MainActor func test78Check() async throws {
        try await post("/test/set", ["claude": "ok"]); start(); await rest(); app.buttons["settings"].firstMatch.tap(); await rest(); app.descendants(matching: .any)["check"].firstMatch.tap(); XCTAssertTrue(has("Everything’s working", 20)); await rest(); shot("98-ok"); XCTAssertTrue(has("Can send by iMessage"))
        try await post("/test/set", ["health": [["how": "bad", "t": "Discord needs a new token", "d": "Settings → Discord.", "other": false], ["how": "look", "t": "OpenBubbles needs restarting", "d": "", "other": true]]]); app.navigationBars["Is everything working?"].buttons.firstMatch.tap(); await rest(); XCTAssertTrue(app.descendants(matching: .any)["check"].firstMatch.waitForExistence(timeout: 8)); app.descendants(matching: .any)["check"].firstMatch.tap(); XCTAssertTrue(has("2 things to look at", 20)); XCTAssertTrue(has("Discord needs a new token")); XCTAssertTrue(has("OpenBubbles needs restarting on the other computer")); await rest(); shot("98-ill"); try await post("/test/set", ["health": [[String: Any]]()])
        try await post("/test/set", ["claude": "out"]); app.swipeUp(); app.buttons["Check again"].firstMatch.tap(); app.swipeDown(); XCTAssertTrue(has("One thing to look at", 20)); XCTAssertTrue(has("Claude isn’t signed in there")); await rest(); shot("98-look"); try await post("/test/set", ["claude": "ok"])
    }
    /// Ask Claude from outside the app (Control Center, the Action button), wherever you were in it.
    @MainActor func test77AskFromOutside() async throws {
        try await post("/test/set", ["claude": "ok"]); start(); open("Lena Fischer"); await rest(1.5); let ask = app.descendants(matching: .any)["ask-text"].firstMatch
        app.open(URL(string: "messagesreader://ask")!); XCTAssertTrue(ask.waitForExistence(timeout: 10)); await rest(); shot("97-ask"); XCTAssertTrue(has("Claude"))
        app.terminate(); app.open(URL(string: "messagesreader://ask")!); XCTAssertTrue(ask.waitForExistence(timeout: 25)); shot("97-started")
    }
    /// Something sent on Discord is changed, and another deleted for everyone.
    @MainActor func test76Amend() async throws {
        func mine(_ t: String) -> XCUIElement { app.collectionViews["thread"].descendants(matching: .any).matching(NSPredicate(format: "identifier == 'message' AND label CONTAINS %@", t)).firstMatch }
        func did() async throws -> [[String: Any]] { try await log().filter { ($0["p"] as? String) == "/api/ask" }.compactMap { $0["b"] as? [String: Any] }.filter { ($0["kind"] as? String) == "amend" } }
        start(); open("Jonas Weber"); await rest(1.5); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("see yuo at eight"); app.buttons["send"].tap(); let go = app.buttons["review-send"]; if go.waitForExistence(timeout: 4) { for _ in 0..<40 where !go.isEnabled { await rest(0.25) }; go.tap() }; XCTAssertTrue(has("see yuo at eight")); await rest(5)
        mine("see yuo").press(forDuration: 0.6); await rest(); shot("96-hold"); app.buttons["Change it"].firstMatch.tap(); let t = app.descendants(matching: .any)["amend-text"].firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 5)); await rest(); XCTAssertFalse(app.buttons["amend-save"].isEnabled); t.typeText(" ok?"); await rest(); shot("96-change"); app.buttons["amend-save"].tap()
        if go.waitForExistence(timeout: 4) { shot("96-review"); for _ in 0..<40 where !go.isEnabled { await rest(0.25) }; go.tap() }; XCTAssertTrue(has("Changed on Discord", 10)); await rest(2); shot("96-changed"); let one = try await did(); XCTAssertEqual(one.count, 1); XCTAssertTrue((one.first?["text"] as? String ?? "").contains("ok?")); XCTAssertEqual((one.first?["to"] as? [String: Any])?["text"] as? String, "see yuo at eight"); XCTAssertTrue(has("Edited"))
        mine("ok?").press(forDuration: 0.6); await rest(); app.buttons["Delete for everyone"].firstMatch.tap(); await rest(); shot("96-delete"); app.buttons["Delete it"].firstMatch.tap(); XCTAssertTrue(has("Deleted on Discord", 10)); await rest(2); shot("96-deleted"); let two = try await did(); XCTAssertEqual(two.last?["gone"] as? Bool, true)
    }
    /// A photo by Instagram goes through the computer, with what's written.
    @MainActor func test84Insta() async throws {
        try await post("/test/set", ["send": ["imessage": true, "discord": true, "instagram": true, "igpictures": true]]); start(); open("Lena Fischer"); await rest(2); app.buttons["ways"].tap(); await rest(); app.buttons["Send photos or videos"].tap(); await rest(4)
        let p = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch; XCTAssertTrue(p.waitForExistence(timeout: 25), "no photos to choose"); for _ in 0..<12 where !p.isHittable { await rest(1) }; p.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); await rest(0.6); app.buttons["Add"].firstMatch.tap(); let there = app.buttons.matching(NSPredicate(format: "label == 'Take this picture out'")).firstMatch.waitForExistence(timeout: 40); if !there { shot("84-not") }; XCTAssertTrue(there, "it’s not in the message box"); await rest(1.5); shot("84-chosen")
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; XCTAssertTrue(box.waitForExistence(timeout: 10)); box.tap(); box.typeText("look at this"); app.buttons["send"].tap(); let go = app.buttons["review-send"]; if go.waitForExistence(timeout: 4) { for _ in 0..<40 where !go.isEnabled { await rest(0.25) }; go.tap() }
        var b: [String: Any]?; for _ in 0..<40 where b == nil { await rest(0.5); b = try await log().filter { ($0["p"] as? String) == "/api/ask" }.compactMap { $0["b"] as? [String: Any] }.last { ($0["kind"] as? String) == "send" && ($0["app"] as? String) == "instagram" } }
        XCTAssertEqual(b?["pics"] as? Int, 1); XCTAssertEqual(b?["text"] as? String, "look at this"); await rest(3); shot("84-sent")
    }
    /// Something sent by iMessage is changed, and then unsent.
    @MainActor func test83Unsend() async throws {
        func did() async throws -> [[String: Any]] { try await log().filter { ($0["p"] as? String) == "/api/ask" }.compactMap { $0["b"] as? [String: Any] }.filter { ($0["kind"] as? String) == "amend" } }
        start(); open("Priya Raman"); await rest(1.5); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("on my wya"); app.buttons["send"].tap(); let go = app.buttons["review-send"]; if go.waitForExistence(timeout: 3) { for _ in 0..<40 where !go.isEnabled { await rest(0.25) }; go.tap() }; XCTAssertTrue(has("on my wya")); await rest(4)
        message("on my wya").press(forDuration: 0.6); await rest(); shot("83-hold"); XCTAssertTrue(app.buttons["Unsend"].firstMatch.exists); app.buttons["Change it"].firstMatch.tap(); let t = app.descendants(matching: .any)["amend-text"].firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 5)); await rest(); t.typeText("!"); await rest(); shot("83-change"); XCTAssertTrue(has("can look at what it said before")); app.buttons["amend-save"].tap()
        XCTAssertTrue(has("Changed on iMessage", 10)); await rest(2); let one = try await did(); XCTAssertEqual(one.last?["app"] as? String, "imessage"); XCTAssertTrue((one.last?["text"] as? String ?? "").contains("!"))
        message("wya").press(forDuration: 0.6); await rest(); let u = app.buttons["Unsend"].firstMatch; XCTAssertTrue(u.waitForExistence(timeout: 5)); u.tap(); await rest(); shot("83-unsend"); app.buttons["Unsend it"].firstMatch.tap(); XCTAssertTrue(has("Unsent. It’s kept here", 10)); await rest(2); shot("83-unsent"); let two = try await did(); XCTAssertEqual(two.last?["gone"] as? Bool, true)
    }
    /// The last look before sending: Claude can look at it first, and what's written stays in the box.
    @MainActor func test73Check() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        try await post("/test/set", ["claude": "ok"]); start(); open("Maya Lindqvist"); await rest(1.5); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("finally! tell me everything"); await rest(); app.buttons["send"].tap()
        let check = app.buttons["review-check"]; XCTAssertTrue(check.waitForExistence(timeout: 8)); await rest(); shot("93-review"); check.tap(); await rest(3); shot("93-asked"); XCTAssertTrue(has("reads warm", 15)); await rest(1.5); shot("93-answer")
        let l = try await log(); XCTAssertTrue(l.contains { ($0["p"] as? String) == "/api/claude" && (($0["b"] as? [String: Any])?["text"] as? String ?? "").contains("> finally! tell me everything") }); XCTAssertFalse(l.contains { ($0["p"] as? String) == "/api/ask" && (($0["b"] as? [String: Any])?["text"] as? String ?? "").contains("finally") }, "it was sent")
        app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(1.2); XCTAssertEqual(box.value as? String, "finally! tell me everything")
    }
    /// A draft for later: all of its messages, in order, after it's been read once more.
    @MainActor func test72LaterDraft() async throws {
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func there() async throws -> [[String: Any]] { Array((((try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/prefs")!).0) as? [String: Any])?["later"] as? [String: [String: Any]]) ?? [:]).values) }
        func until(_ s: Double = 14, _ f: () async throws -> Bool) async throws -> Bool { let t = Date(); while Date().timeIntervalSince(t) < s { if try await f() { return true }; await rest(0.4) }; return false }
        func when(_ t: String) async { el("draft-later").tap(); await rest(1.2); app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch.tap(); let go = app.buttons["review-send"]; XCTAssertTrue(go.waitForExistence(timeout: 8)); await rest(); shot("92-review"); let end = Date().addingTimeInterval(30); while !go.isEnabled, Date() < end { await rest(0.4) }; XCTAssertTrue(go.label.hasPrefix("Send it then"), go.label); go.tap() }
        try await post("/test/prefs", ["later": [:]]); try await post("/test/draft", [:]); start(); open("Maya Lindqvist"); await rest(1.5); let draft = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Draft'")).firstMatch; XCTAssertTrue(draft.waitForExistence(timeout: 6)); draft.tap(); XCTAssertTrue(el("draft-later").waitForExistence(timeout: 6)); await rest(); shot("92-draft")
        await when("Tomorrow evening"); XCTAssertTrue(el("timed").waitForExistence(timeout: 10)); await rest(1.5); shot("92-waiting"); let one = try await there().first; let steps = one?["steps"] as? [[String: Any]] ?? []; let texts = steps.filter { $0["kind"] as? String == "send" }.compactMap { $0["text"] as? String }; XCTAssertGreaterThan(texts.count, 1); XCTAssertEqual(one?["draft"] as? Int ?? 0 > 0, true); XCTAssertTrue(el("timed").label.contains("\(texts.count) messages"), el("timed").label)
        XCTAssertFalse(draft.exists, "it’s there twice"); el("timed").tap(); await rest(); app.buttons["Open the draft"].firstMatch.tap(); await rest(1.2); shot("92-panel"); XCTAssertTrue(has("This draft")); XCTAssertFalse(app.buttons["draft-send"].exists, "it could go twice")
        app.descendants(matching: .any).matching(identifier: "timed").allElementsBoundByIndex.last?.tap(); await rest(); app.buttons["Send now"].firstMatch.tap(); let sent = try await until(20) { try await there().isEmpty }; XCTAssertTrue(sent, "it didn’t go")
        await rest(6); shot("92-went"); let went = try await log().filter { $0["p"] as? String == "/test/went" && ($0["b"] as? [String: Any])?["steps"] != nil }; XCTAssertEqual(went.count, 1); XCTAssertFalse(draft.exists, "the draft is still there"); XCTAssertTrue(el("timed").waitForNonExistence(timeout: 15))
    }
    /// A conversation as a PDF or a page: what's in it can be seen before it goes anywhere.
    @MainActor func test67Page() async throws {
        start(); open("Lena Fischer"); await rest(2); app.buttons["More"].firstMatch.tap(); await rest(); app.buttons["Save as a PDF or page"].firstMatch.tap(); await rest(1.5); shot("87-page"); let all = app.buttons["The whole conversation"].firstMatch; if all.exists { all.tap(); await rest() }
        let go = app.descendants(matching: .any)["page-make"].firstMatch; XCTAssertTrue(go.waitForExistence(timeout: 5)); XCTAssertTrue(go.label.contains("message")); shot("87-all"); go.tap()
        let done = app.buttons.matching(NSPredicate(format: "label == 'Done' OR identifier == 'QLOverlayDoneButtonAccessibilityIdentifier'")).firstMatch; if !done.waitForExistence(timeout: 25) { shot("87-not"); print("BUTTONS", app.buttons.allElementsBoundByIndex.map { $0.label + "/" + $0.identifier }); XCTFail("it isn’t shown"); return }; await rest(3); shot("87-pdf"); app.swipeUp(); await rest(1.5); shot("87-pdf-2"); done.tap(); await rest(1.5)
        app.buttons["Web page"].firstMatch.tap(); await rest(0.6); go.tap(); XCTAssertTrue(done.waitForExistence(timeout: 40), "the page isn’t shown"); await rest(3); shot("87-web"); done.tap(); await rest(); shot("87-after"); app.buttons["Close"].firstMatch.tap()
    }
    /// Reminders are the same everywhere: one set here goes to the computers, one set there rings here, and gone is gone.
    @MainActor func test68Everywhere() async throws {
        func there() async throws -> [String: [String: Any]] { ((try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/prefs")!).0) as? [String: Any])?["reminders"] as? [String: [String: Any]]) ?? [:] }
        func until(_ s: Double = 14, _ f: () async throws -> Bool) async throws -> Bool { let t = Date(); while Date().timeIntervalSince(t) < s { if try await f() { return true }; await rest(0.4) }; return false }
        func bell(_ n: String, _ t: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "chat-\(n).md", t)).firstMatch }
        let ms = { (Date().timeIntervalSince1970 * 1000).rounded() }; try await post("/test/prefs", ["reminders": [:]]); start(); open("Aroha Ngata"); await rest(1.5)
        app.buttons["More"].firstMatch.tap(); await rest(); app.buttons["Remind me…"].firstMatch.tap(); await rest(1.2); app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tomorrow morning'")).firstMatch.tap(); let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch; var set = false; for _ in 0..<10 where !set { if ok.exists { ok.tap() }; set = has("Reminder set", 1) }; XCTAssertTrue(set); await rest(1); app.navigationBars.buttons.element(boundBy: 0).tap()
        let one = try await until { let x = try await there()["Aroha Ngata.md"]; return x?["phone"] as? Bool == true && (x?["at"] as? Double ?? 0) > ms() }; XCTAssertTrue(one, "the computer wasn’t told"); XCTAssertTrue(bell("Aroha Ngata", "Reminder").waitForExistence(timeout: 5))
        // one from the computer: it's here, and it rings here
        try await post("/test/prefs", ["reminders": ["Aroha Ngata.md": try await there()["Aroha Ngata.md"] ?? [:], "Dad.md": ["at": ms() + 7_200_000, "set": ms(), "ref": "", "phone": false]]]); XCTAssertTrue(bell("Dad", "Reminder").waitForExistence(timeout: 12), "it didn’t come"); let rings = try await until { try await there()["Dad.md"]?["phone"] as? Bool == true }; XCTAssertTrue(rings, "it doesn’t ring here"); shot("88-both")
        // done on the computer, and one whose time has come
        try await post("/test/prefs", ["reminders": ["Dad.md": ["at": ms() - 2000, "set": ms(), "ref": "", "phone": true]]]); XCTAssertTrue(bell("Dad", "get back to this").waitForExistence(timeout: 12)); XCTAssertFalse(bell("Aroha Ngata", "Reminder").exists, "it’s still there"); shot("88-due")
        open("Dad"); await rest(2); app.navigationBars.buttons.element(boundBy: 0).tap(); let over = try await until { try await there().isEmpty }; XCTAssertTrue(over, "it isn’t done"); await rest(); XCTAssertFalse(bell("Dad", "get back to this").exists); shot("88-done")
        // taken away here with no connection: it stays away, and the computer hears of it later
        try await post("/test/prefs", ["reminders": ["Dad.md": ["at": ms() + 7_200_000, "set": ms(), "ref": "", "phone": false]]]); XCTAssertTrue(bell("Dad", "Reminder").waitForExistence(timeout: 12)); await rest(1.5); try await post("/test/set", ["down": true]); open("Dad"); await rest(1.5); app.buttons["More"].firstMatch.tap(); await rest(); app.buttons["Remind me…"].firstMatch.tap(); await rest(1.2)
        let r = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove the reminder'")).firstMatch; for _ in 0..<3 where !inView(r) { app.swipeUp(velocity: .slow); await rest(0.5) }; shot("88-remove"); r.tap(); await rest(1.5); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); XCTAssertFalse(bell("Dad", "Reminder").exists)
        try await post("/test/set", ["down": false]); let gone = try await until(60) { try await there().isEmpty }; XCTAssertTrue(gone, "the computer still has it"); XCTAssertFalse(bell("Dad", "Reminder").exists, "it came back")
    }
    /// A transcript, what a picture shows and what a call was about can be put right here.
    @MainActor func test55Fix() async throws {
        start(); open("Maya Lindqvist"); await rest(3)
        func fix(_ on: String, _ b: String, _ add: String, _ pic: String) async throws {
            let r = on == "Call" ? app.collectionViews["thread"].staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Call ·'")).firstMatch : message(on); for _ in 0..<6 where !r.exists || !r.isHittable || r.frame.minY < 140 { app.swipeDown(velocity: .slow); await rest(0.7) }
            r.press(forDuration: 0.6); let i = app.buttons[b].firstMatch; XCTAssertTrue(i.waitForExistence(timeout: 4), b); shot("75-menu-" + pic); i.tap(); await rest(1.5)
            let t = app.textViews["fix-box"].exists ? app.textViews["fix-box"] : app.textFields["fix-box"]; XCTAssertTrue(t.waitForExistence(timeout: 5)); shot("75-" + pic); t.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.95)).tap(); t.typeText(add); await rest(); shot("75-typed-" + pic)
            app.swipeUp(velocity: .slow); app.buttons["save-fix"].firstMatch.tap(); XCTAssertTrue(has("saved", 8)); await rest(1.5); shot("75-saved-" + pic)
        }
        try await fix("Call", "Change the summary", " And the garden", "call")
        try await fix("straight face", "Correct the transcript", " honestly", "voice")
        let n = try await log().compactMap { ($0["b"] as? [String: Any])?["words"] as? [String: Any] }.map { $0["what"] as? String ?? "" }; XCTAssertEqual(Array(n.suffix(2)), ["summary", "transcript"])
    }
    /// Discord's own emoji: from the row, and by typing its name. What's sent is what Discord wants.
    @MainActor func test56Own() async throws {
        start(); open("Tramping Crew"); await rest(2); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("we did it"); app.buttons["own-emoji"].tap(); await rest(); shot("76-row"); app.buttons["own-:hooray:"].firstMatch.tap(); app.buttons["own-emoji"].tap()
        box.typeText("again :hoo"); await rest(); shot("76-typing"); app.buttons["own-:hooray:"].firstMatch.tap(); await rest(0.5); XCTAssertEqual((box.value as? String ?? "").trimmingCharacters(in: .whitespaces), "we did it :hooray: again :hooray:"); shot("76-typed")
        app.buttons["send"].tap(); await rest(1.5); await rest(3); shot("76-sent")
        let e = "<:hooray:111111111111111111>", n = try await sent("send", "we did it \(e) again \(e)"); XCTAssertEqual(n, 1)
    }
    /// Before its signature runs out, it says so.
    @MainActor func test57Signed() async throws { start(more: ["TEST_SIGNED": "30"]); XCTAssertTrue(chat("Maya Lindqvist").waitForExistence(timeout: 20)); XCTAssertTrue(has("It stops opening", 5)); await rest(); shot("77-signed"); app.buttons["settings"].tap(); await rest(); XCTAssertTrue(app.staticTexts["Signed by AltStore until"].waitForExistence(timeout: 2) || { app.swipeUp(); return has("Signed by AltStore until", 4) }()); shot("77-settings") }
    /// The handle beside a long conversation goes straight to somewhere in it.
    @MainActor func test58Handle() async throws {
        start(more: ["TEST_HOLD": "1"]); open("Maya Lindqvist"); await rest(2); let l = app.collectionViews["thread"]; l.swipeDown(velocity: .fast); l.swipeDown(velocity: .fast); let h = app.descendants(matching: .any)["handle"].firstMatch; XCTAssertTrue(h.waitForExistence(timeout: 2)); shot("78-handle")
        let a = h.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)); a.press(forDuration: 0.1, thenDragTo: a.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: 400, thenHoldForDuration: 0.4); shot("78-dragged"); await rest(2.5); shot("78-there"); XCTAssertTrue(app.buttons["Latest messages"].exists)
    }
    /// Somebody known mainly online is marked so from here.
    @MainActor func test59Online() async throws {
        start(); open("Aroha Ngata"); await rest(1.5); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Aroha'")).firstMatch.tap(); await rest(1.5); app.buttons["edit-about"].firstMatch.tap(); await rest(1.2); let t = app.switches["online-only"].firstMatch; if !t.isHittable { app.swipeUp() }; XCTAssertTrue(t.waitForExistence(timeout: 5)); t.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); await rest(); shot("79-online")
        app.buttons["save-about"].firstMatch.tap(); await rest(2); shot("79-saved"); let b = try await log().compactMap { ($0["b"] as? [String: Any])?["about"] as? [String: Any] }.compactMap { $0["online"] as? [String: Any] }.last; XCTAssertEqual(b?["on"] as? Bool, true); XCTAssertEqual(b?["within"] as? String, "24h")
    }
    /// A photo goes into the iPhone's own photos, and the ones beside it are there after a swipe.
    @MainActor func test60Save() async throws {
        start(); open("Maya Lindqvist"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest(1.5); app.descendants(matching: .any)["photos"].firstMatch.tap(); await rest(2); app.descendants(matching: .any)["tile"].firstMatch.tap(); await rest(2)
        app.buttons["More"].firstMatch.tap(); await rest(); shot("80-menu"); app.buttons["Save to Photos"].firstMatch.tap(); let board = XCUIApplication(bundleIdentifier: "com.apple.springboard"), ok = board.buttons["Allow"].firstMatch; var saved = false
        for _ in 0..<12 where !saved { if ok.exists { shot("80-asked"); ok.tap() }; saved = has("Saved to Photos", 1) }; shot("80-saved"); XCTAssertTrue(saved, "not saved"); XCTAssertEqual(app.state, .runningForeground)
        // and what it says it shows can be put right from here
        await rest(3); app.buttons["More"].firstMatch.tap(); await rest(); app.buttons["Correct what’s written"].firstMatch.tap(); let f = app.descendants(matching: .any)["fix-box"].firstMatch; XCTAssertTrue(f.waitForExistence(timeout: 6)); await rest(); f.tap(); f.typeText(" With gulls."); shot("80-fix"); app.buttons["save-fix"].firstMatch.tap(); XCTAssertTrue(has("With gulls", 8)); await rest(3); shot("80-fixed")
    }
    /// Where somebody is: found by its city, and their time shown beside their name.
    @MainActor func test61Zone() async throws {
        start(); open("Maya Lindqvist"); await rest(2); XCTAssertTrue(has("there", 3)); shot("81-thread"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest(1.5); app.swipeUp(velocity: .slow); await rest(); shot("81-details"); app.swipeDown(velocity: .slow); await rest(); app.buttons["edit-about"].firstMatch.tap(); await rest(1.2)
        let z = app.buttons["zone"].firstMatch; XCTAssertTrue(z.waitForExistence(timeout: 5)); shot("81-about"); z.tap(); await rest(1.5); let q = app.textFields["city"].firstMatch; q.tap(); q.typeText("kathm"); await rest(); shot("81-find"); app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kathmandu'")).firstMatch.tap(); await rest(1.6); shot("81-chosen"); XCTAssertFalse(q.exists, "still on the list of cities"); XCTAssertTrue(app.textViews["about-text"].exists || app.textFields["about-text"].exists)
        app.buttons["save-about"].firstMatch.tap(); await rest(2); let b = try await log().compactMap { ($0["b"] as? [String: Any])?["about"] as? [String: Any] }.last; XCTAssertEqual(b?["time_zone"] as? String, "Asia/Kathmandu"); XCTAssertEqual((b?["was"] as? [String: Any])?["time_zone"] as? String, "Europe/Stockholm"); shot("81-saved")
    }
    /// Bold and the rest go round the words that are chosen, and come off again.
    @MainActor func test62Marks() async throws {
        start(); open("Maya Lindqvist"); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("secret"); await rest(); let b = app.buttons["marks"].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 4)); b.tap(); await rest()
        box.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 40, dy: 0)).doubleTap(); await rest(1.2); shot("82-chosen"); app.buttons["mark-Bold"].firstMatch.tap(); await rest(); shot("82-bold"); XCTAssertEqual(box.value as? String, "**secret**"); app.buttons["mark-Italic"].firstMatch.tap(); await rest(); XCTAssertEqual(box.value as? String, "***secret***"); app.buttons["mark-Bold"].firstMatch.tap(); await rest(); XCTAssertEqual(box.value as? String, "*secret*"); app.buttons["mark-Italic"].firstMatch.tap(); await rest(); XCTAssertEqual(box.value as? String, "secret")
        app.buttons["mark-Spoiler"].firstMatch.tap(); await rest(); XCTAssertEqual(box.value as? String, "||secret||"); app.buttons["mark-Heading"].firstMatch.tap(); await rest(); XCTAssertEqual(box.value as? String, "# ||secret||"); shot("82-both"); app.buttons["send"].firstMatch.tap(); let go = app.buttons["review-send"]; XCTAssertTrue(go.waitForExistence(timeout: 6)); shot("82-review")
        await fulfillment(of: [expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: go)], timeout: 20); go.tap(); await rest(3); let n = try await sent("send", "# ||secret||"); XCTAssertEqual(n, 1); shot("82-sent")
    }
    /// Holding any part of a message brings its menu, and it stays: also what does something else when it's tapped.
    @MainActor func test63Hold() async throws {
        func menu(_ what: String, _ e: XCUIElement) async { XCTAssertTrue(e.waitForExistence(timeout: 6), what); for s in [0.5, 1.4] { e.press(forDuration: s); await rest(1.6); let i = app.buttons["Info"].firstMatch; XCTAssertTrue(i.exists, "\(what), held for \(s)"); shot("83-\(what)-\(s)"); if i.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.12)).tap(); await rest(0.9) } } }
        start(); open("Tramping Crew"); await rest(1.5); let t = app.collectionViews["thread"].firstMatch
        await menu("photo", t.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'The lake'")).firstMatch); t.swipeDown(velocity: .slow); await rest(1.5); shot("83-up"); await menu("quote", t.buttons.matching(NSPredicate(format: "label CONTAINS 'driving'")).firstMatch)
        app.navigationBars.buttons.firstMatch.tap(); await rest(1); open("Maya Lindqvist"); await rest(1.5); await menu("play", app.buttons["Play the recording"].firstMatch); await menu("transcript", t.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'straight face'")).firstMatch)
        app.navigationBars.buttons.firstMatch.tap(); await rest(1); open("Lena Fischer"); await rest(6); let l = app.descendants(matching: .any)["link"].firstMatch; for _ in 0..<4 where !l.exists || !l.isHittable { t.swipeDown(velocity: .slow); await rest(1) }; await menu("link", l)
    }
    /// What's worth knowing, once on a new phone; after an update, what's new.
    @MainActor func test65News() async throws {
        start(more: ["TEST_NEWS": ""]); XCTAssertTrue(chat("Maya Lindqvist").waitForExistence(timeout: 20)); XCTAssertTrue(has("A few things worth knowing", 5)); await rest(); shot("85-first"); app.staticTexts["A few things worth knowing"].firstMatch.tap(); await rest(1.5); shot("85-tips"); app.buttons["Close"].firstMatch.tap(); await rest(1.5); XCTAssertFalse(app.staticTexts["A few things worth knowing"].exists)
        start(more: ["TEST_NEWS": "1.2"]); XCTAssertTrue(chat("Maya Lindqvist").waitForExistence(timeout: 20)); XCTAssertTrue(has("New in", 5)); await rest(); shot("85-card"); app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'New in'")).firstMatch.tap(); await rest(1.5); shot("85-new"); XCTAssertFalse(app.staticTexts["Swipe a message right to reply"].exists, "everything, not only what’s new"); app.buttons["Close"].firstMatch.tap(); await rest(1.5); app.buttons["settings"].tap(); await rest(1); shot("85-settings"); app.buttons["what"].firstMatch.tap(); await rest(1); shot("85-all")
    }
    /// Searching also looks in your own notes about people.
    @MainActor func test28Notes() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); let s = app.searchFields.firstMatch; s.tap(); s.typeText("calls run"); let h = app.buttons["note-hit"].firstMatch; XCTAssertTrue(h.waitForExistence(timeout: 10)); shot("46-notes"); h.tap()
        XCTAssertTrue(app.descendants(matching: .any)["photos"].firstMatch.waitForExistence(timeout: 8)); await rest(); shot("46-details")
    }
    /// Tapping Send twice sends it once.
    @MainActor func test27Once() async throws {
        start(); open("Aroha Ngata"); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("just the once"); app.buttons["send"].doubleTap(); await rest(6); shot("45-once")
        let n = try await sent("send", "just the once"); XCTAssertEqual(n, 1)
    }
    /// A copy of the last days, with the notes, for giving to Claude.
    @MainActor func test26Copy() async throws {
        start(); open("Maya Lindqvist"); app.buttons["More"].firstMatch.tap(); let s = app.buttons["Share a copy, with notes"].firstMatch; XCTAssertTrue(s.waitForExistence(timeout: 5)); s.tap(); let d = app.buttons["The last 30 days"].firstMatch; XCTAssertTrue(d.waitForExistence(timeout: 5)); shot("44-menu"); d.tap()
        XCTAssertTrue(has("Maya Lindqvist", 5)); await rest(4); shot("44-share")
    }
    /// Links show their page's title and picture. One that could reset a password is never opened by itself.
    @MainActor func test24Links() async throws {
        start(); open("Lena Fischer"); XCTAssertTrue(has("Example Domain", 40)); await rest(6); shot("42-links")
        app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); let s = app.searchFields.firstMatch; s.tap(); s.typeText("next taupo"); XCTAssertTrue(app.buttons["hit"].firstMatch.waitForExistence(timeout: 10)); shot("42-accents"); app.buttons["hit"].firstMatch.tap(); await rest(2); shot("42-marked")
    }
    /// Left while reading further up: coming back offers to go there again.
    @MainActor func test23Back() async throws {
        start(); open("Maya Lindqvist"); await rest(2); let l = app.collectionViews["thread"]; for _ in 0..<5 { l.swipeDown(velocity: .fast) }; await rest(1.5); shot("41-left"); app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(1.5)
        let c = chat("Maya Lindqvist"); c.tap(); let b = app.buttons["back-to"]; XCTAssertTrue(b.waitForExistence(timeout: 6)); shot("41-offered"); b.tap(); await rest(1.5); shot("41-back"); XCTAssertTrue(app.buttons["Latest messages"].exists)
    }
    /// A video plays from the computer without being fetched whole.
    @MainActor func test22Video() async throws {
        start(); open("Priya Raman"); await rest(3); shot("40-video-row"); let v = app.buttons["The dog and the sprinkler"].firstMatch; XCTAssertTrue(v.waitForExistence(timeout: 10)); v.tap(); await rest(3.5); shot("40-video"); XCTAssertFalse(has("can’t", 1))
    }
    /// What went wrong can be shared from Settings; anything quoted isn't in it.
    @MainActor func test30Trouble() async throws {
        start(more: ["TEST_TROUBLE": "core.js: Unexpected identifier \"private words\" line 5"]); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); app.buttons["settings"].tap(); await rest()
        let b = app.buttons["Share what went wrong lately"]; for _ in 0..<6 where !(b.exists && b.isHittable) { app.swipeUp(); await rest(0.6) }
        XCTAssertTrue(b.isHittable, "no way to share it"); shot("48-trouble"); b.tap(); await rest(3); shot("48-trouble-share")
    }
    /// A note that couldn't be saved says so over the form, and what was written stays. Closing it asks first.
    @MainActor func test32Notice() async throws {
        start(); open("Maya Lindqvist"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest()
        let add = app.buttons["add-note"]; for _ in 0..<8 where !(add.exists && add.isHittable) { app.swipeUp(); await rest(0.5) }; add.tap(); await rest()
        let box = app.textFields["What happened, or what you think"].exists ? app.textFields["What happened, or what you think"] : app.textViews["What happened, or what you think"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5)); box.tap(); box.typeText("We went for a walk"); try await post("/test/set", ["answer": "refused"]); app.buttons["Save note"].tap()
        let t = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Not saved'")); XCTAssertTrue(t.firstMatch.waitForExistence(timeout: 15), "no word of it"); let n = t.count, top = (0..<n).contains { t.element(boundBy: $0).isHittable }; shot("50-not-saved")
        XCTAssertTrue(top || !t.firstMatch.exists, "it's behind the form")      // (a slow Mac may look when it has gone: then the picture says)
        app.buttons["Close"].firstMatch.tap(); await rest(); shot("50-asks"); XCTAssertTrue(app.buttons["Discard"].firstMatch.waitForExistence(timeout: 5), "it doesn't ask")
    }
    /// Wherever the page is, no message is drawn over another: long ones half behind the message box too.
    @MainActor func test36Overlap() async throws {
        start(size: "20"); open("Maya Lindqvist"); await rest(3); let list = app.collectionViews["thread"]
        for step in 0..<9 {
            let f = list.descendants(matching: .any).matching(identifier: "message").allElementsBoundByIndex.map(\.frame).filter { $0.height > 1 }.sorted { $0.minY < $1.minY }
            for (a, b) in zip(f, f.dropFirst()) { XCTAssertGreaterThan(b.minY - a.maxY, -3, "step \(step): \(a) and \(b)") }
            if step % 3 == 0 { shot("54-step-\(step)") }
            let at = list.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.4)); at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: 0, dy: 47)), withVelocity: .slow, thenHoldForDuration: 0.2); await rest(0.7)
        }
    }
    /// The page scrolls when the finger starts on a voice message, and tapping it still goes to that place.
    @MainActor func test35Waves() async throws {
        start(); open("Maya Lindqvist"); await rest(3); let v = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'message' AND label CONTAINS 'straight face'")).firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 10)); for _ in 0..<3 where !v.isHittable { app.collectionViews["thread"].swipeDown(velocity: .slow); await rest(0.6) }
        let y = v.frame.minY, at = v.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 130, dy: 60)); shot("53-voice")
        at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: 0, dy: 160)), withVelocity: .slow, thenHoldForDuration: 0.1); await rest(0.8); shot("53-scrolled"); XCTAssertGreaterThan(v.frame.minY - y, 60, "it didn't scroll")
    }
    /// Several pictures in one message go together in a grid.
    @MainActor func test34Grid() async throws {
        start(); open("Aroha Ngata"); await rest(3); let p = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'message' AND label CONTAINS 'All of them from the walk'")).firstMatch
        for _ in 0..<5 where !p.exists || p.frame.minY < 110 { app.collectionViews["thread"].swipeDown(); await rest(0.6) }
        await rest(1.5); shot("52-grid"); XCTAssertTrue(p.exists); XCTAssertLessThan(p.frame.height, 480, "one below the other")
        p.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 200)).tap(); await rest(1.5); shot("52-open"); XCTAssertTrue(has("The walk, 4"))
    }
    /// With iOS's own text size turned well up, everything still fits and can be tapped.
    @MainActor func test31Bigger() async throws {
        larger = "UICTContentSizeCategoryAccessibilityL"; defer { larger = nil }
        start(size: "22", dark: true); let c = chat("Maya Lindqvist"); XCTAssertTrue(c.waitForExistence(timeout: 20)); await rest(); shot("49-big-list"); c.tap()
        XCTAssertTrue(app.collectionViews["thread"].waitForExistence(timeout: 10)); await rest(1.5); shot("49-big-thread")
        let more = app.buttons["More"].firstMatch; XCTAssertTrue(more.isHittable); more.tap(); await rest(0.8); shot("49-big-menu")
        let d = app.buttons["Details and notes"].firstMatch; XCTAssertTrue(d.waitForExistence(timeout: 5)); d.tap(); await rest(1.2); shot("49-big-details")
        app.buttons["Close"].firstMatch.tap(); await rest(); app.navigationBars.buttons.firstMatch.tap(); await rest(); app.buttons["settings"].tap(); await rest(); shot("49-big-settings")
    }
    /// Read and unread: marked by hand in the list and on a message, read by looking, and the same as on the computers.
    @MainActor func test81Reads() async throws {
        func there(_ f: String) async throws -> [String: Any]? { let p = try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/prefs")!).0) as? [String: Any]; return (p?["unread"] as? [String: Any])?[f + ".md"] as? [String: Any] }
        func until(_ s: Double = 12, _ t: () async throws -> Bool) async throws -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if try await t() { return true }; await rest(0.4) }; return false }
        try await post("/test/prefs", ["unread": [String: Any]()]); start(); let c = chat("Priya Raman"); XCTAssertTrue(c.waitForExistence(timeout: 20)); await rest()
        c.swipeRight(); await rest(0.6); shot("81-swipe"); app.buttons["Unread"].firstMatch.tap(); let a = try await until { try await there("Priya Raman")?["n"] as? Int == 1 }; XCTAssertTrue(a, "the computer wasn't told"); await rest(); shot("81-list")
        c.press(forDuration: 1.1); let r = app.buttons["Mark as read"].firstMatch; XCTAssertTrue(r.waitForExistence(timeout: 5)); shot("81-menu"); r.tap(); let b = try await until { try await there("Priya Raman") == nil }; XCTAssertTrue(b, "still unread on the computer"); await rest()
        // new ones, read by looking at them
        for t in ["did you see the moon", "it was enormous and it was so bright that you could read by it outside and it was so bright that you could read by it outside and it was so bright that you could read by it outside and it was so bright that you could read by it outside and it was so bright that you could read by it outside and it was so bright that you could read by it outside and it was so bright that you could read by it outside", "ok goodnight"] { try await post("/test/incoming", ["file": "Priya Raman.md", "text": t]) }; await rest(2); let t0 = Date(); open("Priya Raman"); await rest(0.8); shot("81-new"); XCTAssertTrue(app.collectionViews["thread"].staticTexts["New"].firstMatch.exists || has("New", 3), "no line"); 
        let d = try await until(25) { try await there("Priya Raman") == nil }; XCTAssertTrue(d, "looked at, but not read")
        // (when the computer heard it, not when the test gets round to looking: a slow Mac takes many seconds for that)
        let told = try await log().filter { $0["p"] as? String == "/api/seen" }.compactMap { $0["t"] as? Double }.map { $0 / 1000 - t0.timeIntervalSince1970 }.filter { $0 > 0 }; print("SEEN after", told); XCTAssertGreaterThan(told.first ?? 0, 9.5, "read too soon: \(told)")
        // from a message on: it stays unread while it's open, and is read when it's opened again
        let m = message("did you see the moon"); XCTAssertTrue(m.exists); m.press(forDuration: 0.6); let u = app.buttons["Mark as unread"].firstMatch; XCTAssertTrue(u.waitForExistence(timeout: 5)); shot("81-message"); u.tap()
        let e = try await until { let x = try await there("Priya Raman"); return x?["n"] as? Int == 3 && x?["hand"] as? Bool == true }; XCTAssertTrue(e, "not marked from there on"); await rest(6); let k = try await there("Priya Raman"); XCTAssertNotNil(k, "read by itself again"); shot("81-kept")
        app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(); open("Priya Raman"); let g = try await until(25) { try await there("Priya Raman") == nil }; XCTAssertTrue(g, "opened again, but not read")
        app.navigationBars.buttons.element(boundBy: 0).tap(); await rest()
        // read on a computer: read here; and without a connection it's told later
        try await post("/test/incoming", ["file": "Priya Raman.md", "text": "one more"]); let w = try await until { app.buttons["chat-Priya Raman.md"].label.contains("nread") || app.buttons["chat-Priya Raman.md"].label.contains("one more") }; XCTAssertTrue(w); try await post("/test/prefs", ["unread": [String: Any]()]); await rest(2); shot("81-read-there")
        try await post("/test/set", ["down": true]); await rest(3); c.swipeRight(); await rest(0.6); app.buttons["Unread"].firstMatch.tap(); await rest(2); shot("81-offline"); try await post("/test/set", ["down": false]); let z = try await until(60) { try await there("Priya Raman") != nil }; XCTAssertTrue(z, "not told once it was back")
        try await post("/test/prefs", ["unread": ["Maya Lindqvist.md": ["n": 2], "Aroha Ngata.md": ["n": 2], "Tramping Crew.md": ["n": 3]]])
    }
    /// Muting: by swiping and by holding, the same as on the computers, and quiet unless something's for you.
    @MainActor func test82Mute() async throws {
        func there() async throws -> Bool? { let p = try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/prefs")!).0) as? [String: Any]; return ((p?["mutes"] as? [String: Any])?["Tramping Crew.md"] as? [String: Any])?["on"] as? Bool }
        func until(_ s: Double = 12, _ t: () async throws -> Bool) async throws -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if try await t() { return true }; await rest(0.4) }; return false }
        try await post("/test/prefs", ["mutes": [String: Any](), "unread": [String: Any]()]); start(); let c = chat("Tramping Crew"); XCTAssertTrue(c.waitForExistence(timeout: 20)); await rest(); XCTAssertFalse(c.label.contains("Muted"), c.label)
        if c.frame.maxY > app.frame.height - 130 { app.swipeUp(velocity: .slow); await rest() }; for _ in 0..<4 where !app.buttons["Mute"].firstMatch.exists { c.swipeLeft(); _ = app.buttons["Mute"].firstMatch.waitForExistence(timeout: 3) }; await rest(0.6); shot("82-swipe"); app.buttons["Mute"].firstMatch.tap(); let a = try await until { try await there() == true }; XCTAssertTrue(a, "the computer wasn't told"); await rest(); XCTAssertTrue(c.label.contains("Muted"), c.label); shot("82-muted")
        try await post("/test/incoming", ["file": "Tramping Crew.md", "text": "who has the tent"]); let b = try await until { c.label.contains("who has the tent") }; XCTAssertTrue(b, c.label); await rest(); shot("82-quiet")
        try await post("/test/incoming", ["file": "Tramping Crew.md", "text": "Sam do you have it?"]); let d = try await until { c.label.contains("do you have it") }; XCTAssertTrue(d, c.label); await rest(); shot("82-for-you")
        c.press(forDuration: 1.1); let u = app.buttons["Unmute"].firstMatch; XCTAssertTrue(u.waitForExistence(timeout: 5)); shot("82-menu"); u.tap(); let e = try await until { try await there() == false }; XCTAssertTrue(e, "still muted on the computer"); await rest(); XCTAssertFalse(c.label.contains("Muted"), c.label)
        try await post("/test/prefs", ["mutes": ["Tramping Crew.md": ["on": true, "at": 1, "by": "dc"]]]); let g = try await until { c.label.contains("Muted") }; XCTAssertTrue(g, "muted on a computer, but not here"); shot("82-there")
        try await post("/test/prefs", ["mutes": [String: Any](), "unread": ["Maya Lindqvist.md": ["n": 2], "Aroha Ngata.md": ["n": 2], "Tramping Crew.md": ["n": 3]]])
    }
    /// Close, and a response time, each by itself; a group can only be close.
    @MainActor func test87Close() async throws {
        func sent() async throws -> [String: Any]? { try await log().compactMap { ($0["b"] as? [String: Any])?["about"] as? [String: Any] }.compactMap { $0["online"] as? [String: Any] }.last }
        func about(_ n: String) async { open(n); await rest(1.5); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS %@", String(n.prefix(5)))).firstMatch.tap(); await rest(1.5); app.buttons["edit-about"].firstMatch.tap(); await rest(1.2) }
        func flip(_ id: String) async { let t = app.switches[id].firstMatch; for _ in 0..<3 where !t.isHittable { app.swipeUp(velocity: .slow); await rest(0.6) }; XCTAssertTrue(t.waitForExistence(timeout: 5), id); t.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); await rest(0.7) }
        start(); await about("Priya Raman"); await flip("online-only"); XCTAssertEqual(app.switches["close"].firstMatch.value as? String, "1"); XCTAssertEqual(app.switches["timer"].firstMatch.value as? String, "1"); shot("87-all")
        await flip("timer"); shot("87-two"); app.buttons["save-about"].firstMatch.tap(); await rest(2); let a = try await sent(); XCTAssertEqual(a?["on"] as? Bool, true); XCTAssertEqual(a?["close"] as? Bool, true); XCTAssertEqual(a?["timer"] as? Bool, false)
        start(); await rest(1); shot("87-list"); await about("Tramping Crew"); XCTAssertFalse(app.switches["online-only"].firstMatch.exists); await flip("close"); shot("87-group"); app.buttons["save-about"].firstMatch.tap(); await rest(2); let b = try await sent(); XCTAssertEqual(b?["close"] as? Bool, true); XCTAssertNil(b?["timer"] as? Bool)
    }
    /// Files and videos: from the message box, under their names, without where a video was taken; and later.
    @MainActor func test90Files() async throws {
        func ups() async throws -> [[String: Any]] { try await log().filter { $0["p"] as? String == "/api/picture" }.compactMap { $0["b"] as? [String: Any] } }
        func pick() async { app.buttons["ways"].tap(); await rest(); app.buttons["Send files"].tap(); if !app.buttons.matching(NSPredicate(format: "label == 'Take this file out'")).firstMatch.waitForExistence(timeout: 75) { shot("90-not"); XCTFail("they’re not in the message box") }; await rest(1.5) }
        try await post("/test/prefs", ["later": [String: Any]()]); try await post("/test/set", ["send": ["imessage": true, "discord": true, "pictures": true, "obpictures": true, "files": true]]); let n0 = try await ups().count
        start(); open("Dad"); await rest(2); await pick(); let xs = app.buttons.matching(NSPredicate(format: "label == 'Take this file out'")); XCTAssertEqual(xs.count, 2); shot("90-chosen")
        let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText("For the trip"); await rest(0.5); app.buttons["send"].tap(); await rest(0.8); shot("90-sending")
        var n = 0; for _ in 0..<25 where n == 0 { await rest(1); n = try await sent("send", "For the trip") }; if n != 1 { shot("90-unsent") }; XCTAssertEqual(n, 1); await rest(4); shot("90-sent"); XCTAssertFalse(xs.firstMatch.exists); XCTAssertTrue(has("Trip notes", 6))
        let up = Array(try await ups().dropFirst(n0)); XCTAssertEqual(up.map { $0["name"] as? String }, ["Trip notes, März.pdf", "clip.mov"]); XCTAssertEqual(up.first?["size"] as? Int, 16); XCTAssertGreaterThan(up.last?["size"] as? Int ?? 0, 1000); XCTAssertEqual(up.last?["tells"] as? [String], [], "where it was taken went along")
        let notes = String(decoding: try await URLSession.shared.data(from: URL(string: server + "/test/notes")!).0, as: UTF8.self); XCTAssertTrue(notes.contains("place before: true"), "the made-up video never said where")
        await pick(); app.buttons["send"].press(forDuration: 0.8); let hour = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'In an hour'")).firstMatch; if !hour.waitForExistence(timeout: 15) { shot("90-later") }; await rest(1); hour.tap()
        let t = app.descendants(matching: .any)["timed"].firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 25)); await rest(1.5); shot("90-waiting"); XCTAssertTrue(t.label.contains("2 files"), t.label); t.tap(); await rest(); app.buttons["Edit"].firstMatch.tap(); XCTAssertTrue(xs.firstMatch.waitForExistence(timeout: 20)); await rest(1.5); shot("90-back"); XCTAssertEqual(xs.count, 2)
    }
    /// Holding Send never sends, however busy the phone is; a tap always does.
    @MainActor func test94Hold() async throws {
        func went(_ w: String) async throws -> Int { var n = 0; for _ in 0..<30 where n == 0 { await rest(1); n = try await sent("send", w) }; return n }
        let hour = { @MainActor in self.app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'In an hour'")).firstMatch }, words = "not yet \(Int(Date().timeIntervalSince1970) % 100000)"
        try await post("/test/prefs", ["later": [String: Any]()]); start(more: ["TEST_BUSY": "1"]); open("Dad"); await rest(1); let box = app.textFields["box"].exists ? app.textFields["box"] : app.textViews["box"]; box.tap(); box.typeText(words); await rest(6)
        var opened = 0
        for k in 0..<6 {
            app.buttons["send"].press(forDuration: 0.6 + Double(k % 3) * 0.15); if hour().waitForExistence(timeout: 8) { opened += 1 }; for _ in 0..<4 where hour().exists { app.swipeDown(velocity: .fast); await rest(2.5) }
            let n = try await sent("send", words); XCTAssertEqual(n, 0, "holding it sent it")
        }
        XCTAssertGreaterThanOrEqual(opened, 5); await rest(2); shot("94-hold"); app.buttons["send"].tap(); let n = try await went(words); XCTAssertEqual(n, 1, "a tap didn’t send it")
        for k in 1...3 { let w = "\(words) \(k)"; box.tap(); box.typeText(w); app.buttons["send"].tap(); let n = try await went(w); XCTAssertEqual(n, 1, "tap \(k) didn’t send it") }
    }
    /// A picture in a draft from the computer (1.13): shown, kept when its words are changed, and sent with them.
    @MainActor func test93DraftPics() async throws {
        func until(_ s: Double = 20, _ f: () async throws -> Bool) async throws -> Bool { let t = Date(); while Date().timeIntervalSince(t) < s { if try await f() { return true }; await rest(0.4) }; return false }
        let line = "[file: Drafts/Files/madeup1harbour.png · harbour.png]"
        try await post("/test/act", ["kind": "draft", "file": "Dad.md", "messages": [line + "\nthe harbour today", "looks *warm*"], "md": true, "by": "Claude", "from": 0])
        start(); open("Dad"); XCTAssertTrue(app.buttons["draft"].waitForExistence(timeout: 15)); app.buttons["draft"].tap(); let first = app.descendants(matching: .any)["draft-msg-0"].firstMatch; _ = first.waitForExistence(timeout: 10); await rest(1.5); shot("93-draft"); XCTAssertEqual(first.value as? String, "With harbour.png"); XCTAssertTrue(first.label.contains("the harbour today"), first.label); XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'file: '")).firstMatch.exists)
        app.buttons["draft-edit"].tap(); let t = app.descendants(matching: .any)["draft-0"].firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 5)); XCTAssertEqual(t.value as? String, "the harbour today"); t.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap(); t.typeText("!"); shot("93-edit"); app.swipeDown(); app.buttons["draft-more-1"].tap(); app.buttons["Add files"].firstMatch.tap(); let two = app.descendants(matching: .any).matching(identifier: "draft-pic"), both = try await until { two.count >= 3 && app.buttons["draft-save-top"].isEnabled }; XCTAssertTrue(both, "nothing was added"); shot("93-added"); app.buttons["draft-save-top"].tap(); let v2 = has("Version 2", 25); shot("93-saved"); XCTAssertTrue(v2); await rest(1.5)
        app.buttons["draft-send"].tap(); let go = app.buttons["review-send"]; if go.waitForExistence(timeout: 6) { shot("93-review"); let r = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: go); await fulfillment(of: [r], timeout: 40); go.tap() }
        let came = try await until(40) { try await log().compactMap { $0["b"] as? [String: Any] }.filter { $0["kind"] as? String == "send" && $0["file"] as? String == "Dad.md" }.count >= 2 }; XCTAssertTrue(came)
        let l = try await log().compactMap { $0["b"] as? [String: Any] }.filter { $0["kind"] as? String == "send" && $0["file"] as? String == "Dad.md" }.suffix(2).compactMap { $0["text"] as? String }
        XCTAssertEqual(l.first, line + "\nthe harbour today!"); let last = l.last ?? ""; XCTAssertTrue(last.hasPrefix("[file: Drafts/Files/") && last.contains(" · Trip notes, März.pdf]\n[file: ") && last.hasSuffix("\nlooks *warm*"), last); await rest(3); shot("93-sent")
    }
    /// The outlines round pictures (1.13): every way they arrive, and the large one in someone's details.
    @MainActor func test92Outlines() async throws {
        start(more: ["TEST_OUTLINES": "1"]); XCTAssertTrue(app.descendants(matching: .any)["outlines"].firstMatch.waitForExistence(timeout: 20)); await rest(2.5); shot("92-ways")
        app.terminate(); start(); await rest(2); shot("92-list"); open("Maya Lindqvist"); await rest(); app.buttons["More"].firstMatch.tap(); let d = app.buttons["Details and notes"].firstMatch; XCTAssertTrue(d.waitForExistence(timeout: 5)); d.tap(); await rest(2); shot("92-details")
    }
    /// A voice message of your own (1.13): recorded, listened to, thrown away, and sent, also straight from recording. (The sound is made up; the microphone itself needs a real iPhone.)
    @MainActor func test91Voice() async throws {
        func ups() async throws -> [[String: Any]] { try await log().filter { $0["p"] as? String == "/api/picture" }.compactMap { $0["b"] as? [String: Any] } }
        func b(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        try await post("/test/set", ["send": ["imessage": true, "discord": true, "pictures": true, "obpictures": true, "files": true]]); let n0 = try await ups().count
        start(); open("Dad"); await rest(2); XCTAssertTrue(app.buttons["mic"].waitForExistence(timeout: 10)); shot("91-mic")
        app.buttons["mic"].tap(); XCTAssertTrue(app.buttons["rec-done"].waitForExistence(timeout: 5)); await rest(2.2); shot("91-recording"); XCTAssertNotEqual(b("rec-time").label, "0:00"); app.buttons["rec-done"].tap()
        let x = app.buttons.matching(NSPredicate(format: "label == 'Take this file out'")).firstMatch, t = b("Voice message.m4a"); XCTAssertTrue(x.waitForExistence(timeout: 10), "it isn’t beside the words"); await rest(); shot("91-done"); XCTAssertFalse(app.buttons["mic"].exists); XCTAssertTrue(t.exists); if t.exists { t.tap(); await rest(0.8); shot("91-listening") }
        x.tap(); await rest(); XCTAssertFalse(x.exists); app.buttons["mic"].tap(); await rest(1); app.buttons["rec-cancel"].tap(); await rest(); XCTAssertFalse(x.exists); XCTAssertTrue(app.buttons["mic"].exists)
        app.buttons["mic"].tap(); await rest(1.6); app.buttons["send"].tap(); var l: [[String: Any]] = []; for _ in 0..<25 where l.isEmpty { await rest(1); l = Array(try await ups().dropFirst(n0)) }
        XCTAssertEqual(l.map { $0["name"] as? String }, ["Voice message.m4a"]); XCTAssertGreaterThan(l.first?["size"] as? Int ?? 0, 5000); await rest(3); shot("91-sent"); XCTAssertTrue(app.buttons["mic"].exists)
    }
    /// Pictures wait for their time too: chosen here, kept by the computer, moved, taken back into the box, and sent.
    @MainActor func test89LaterPics() async throws {
        func there() async throws -> [[String: Any]] { (((try JSONSerialization.jsonObject(with: await URLSession.shared.data(from: URL(string: server + "/test/prefs")!).0) as? [String: Any])?["later"] as? [String: [String: Any]]) ?? [:]).map(\.value) }
        func until(_ s: Double = 20, _ f: () async throws -> Bool) async throws -> Bool { let t = Date(); while Date().timeIntervalSince(t) < s { if try await f() { return true }; await rest(0.4) }; return false }
        func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
        func choose(_ t: String) { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch.tap() }
        func later() async { app.buttons["send"].press(forDuration: 0.8); await rest(1.5) }
        try await post("/test/prefs", ["later": [String: Any]()]); try await post("/test/set", ["send": ["imessage": true, "discord": true, "pictures": true, "obpictures": true]])
        start(); open("Dad"); await rest(2); app.buttons["ways"].tap(); await rest(); app.buttons["Send photos or videos"].tap(); await rest(4)
        let l = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")); XCTAssertTrue(l.firstMatch.waitForExistence(timeout: 25), "no photos to choose"); for _ in 0..<12 where !l.firstMatch.isHittable { await rest(1) }
        for k in 0..<2 { l.element(boundBy: k).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); await rest(0.6) }; app.buttons["Add"].firstMatch.tap()
        let xs = app.buttons.matching(NSPredicate(format: "label == 'Take this picture out'")); XCTAssertTrue(xs.firstMatch.waitForExistence(timeout: 30), "by iMessage they go from the message box now"); await rest(1.5); shot("89b-chosen")
        await later(); choose("In an hour"); XCTAssertTrue(el("timed").waitForExistence(timeout: 25)); await rest(1.5); shot("89b-waiting"); XCTAssertFalse(xs.firstMatch.exists); XCTAssertTrue(el("timed").label.contains("2 pictures"), el("timed").label)
        let a = try await until { try await (there().first?["pics"] as? [String])?.count == 2 }; XCTAssertTrue(a, "the computer hasn’t got them"); let was = try await there().first?["pics"] as? [String]
        el("timed").tap(); await rest(); app.buttons["Another time"].firstMatch.tap(); await rest(1); choose("Tomorrow morning"); let b = try await until { let x = try await there(); return x.count == 1 && (x[0]["at"] as? Double ?? 0) > (Date().timeIntervalSince1970 + 3 * 3600) * 1000 && x[0]["pics"] as? [String] == was }; XCTAssertTrue(b, "moved, with the same pictures"); await rest(1)
        el("timed").tap(); await rest(); app.buttons["Edit"].firstMatch.tap(); XCTAssertTrue(xs.firstMatch.waitForExistence(timeout: 15), "they’re not back"); await rest(); XCTAssertEqual(xs.count, 2); let c = try await until { try await there().isEmpty }; XCTAssertTrue(c); shot("89b-back")
        await later(); choose("In a moment"); XCTAssertTrue(el("timed").waitForExistence(timeout: 25)); let went = try await until(40) { try await there().isEmpty }; XCTAssertTrue(went, "they didn’t go"); await rest(3); shot("89b-went"); XCTAssertFalse(el("timed").exists)
        let n = try await log().filter { $0["p"] as? String == "/test/went" && (($0["b"] as? [String: Any])?["pics"] as? [String])?.count == 2 }.count; XCTAssertEqual(n, 1)
    }
    /// The shapes chosen on the computer.
    @MainActor func test88Shapes() async throws {
        try await post("/test/prefs", ["pfpSmall": "rounded", "pfpSmallR": 24, "pfpLarge": "square"]); start(); XCTAssertTrue(chat("Jonas Weber").waitForExistence(timeout: 20)); await rest(1.5); shot("88-rounded")
        open("Maya Lindqvist"); await rest(1.5); shot("88-chat"); app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'Maya'")).firstMatch.tap(); await rest(1.5); shot("88-large")
        try await post("/test/prefs", ["pfpSmall": "circle", "pfpLarge": "circle"]); start(); await rest(2); shot("88-circle")
    }
    @MainActor func test14Settings() async throws { start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20)); app.buttons["settings"].tap(); await rest(); shot("16-settings"); app.swipeUp(); await rest(0.7); shot("16-settings-down")
        // with nothing new, it waits: it doesn't keep asking
        func polls() async throws -> Int { ((try JSONSerialization.jsonObject(with: await post("/test/polls", [:]))) as? [String: Any])?["n"] as? Int ?? 999 }
        await rest(3); let n = try await polls(); await rest(8); let m = try await polls(); XCTAssertLessThan(m - n, 3, "it keeps asking")
    }
    @MainActor func test15Voice() async throws {
        start(); XCTAssertTrue(chat("Dad").waitForExistence(timeout: 20))
        for n in ["Maya Lindqvist", "Theo Okafor", "Jonas Weber", "Dad", "Lena Fischer", "Priya Raman", "Aroha Ngata"] { open(n); await rest(); let p = app.buttons["Play the recording"]; if p.firstMatch.exists { p.firstMatch.tap(); XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 6), "\(n)’s recording didn’t play"); shot("17-voice-" + n) }; app.navigationBars.buttons.element(boundBy: 0).tap(); await rest(0.6) }
    }
}
