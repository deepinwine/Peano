import XCTest

@MainActor final class DeskTests:XCTestCase {
    var app:XCUIApplication!
    let suite=UUID().uuidString
    override func setUpWithError() throws {
        continueAfterFailure=false
        app=XCUIApplication()
        app.launchArguments=["-uiFixtures","-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["PEANO_TEST_ID"]=suite
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(element("library").waitForExistence(timeout:12))
    }
    override func tearDownWithError() throws {app.terminate()}
    func element(_ name:String)->XCUIElement {app.descendants(matching:.any).matching(identifier:name).firstMatch}
    func tap(_ name:String,file:StaticString=#filePath,line:UInt=#line) {
        let e=element(name)
        if name.hasPrefix("fixture-") || ["standaloneClock","calibration"].contains(name) {
            let list=app.collectionViews.firstMatch
            XCTAssertTrue(list.waitForExistence(timeout:4),file:file,line:line)
            for _ in 0..<6 {
                if e.exists && e.isHittable {break}
                let from=list.coordinate(withNormalizedOffset:CGVector(dx:0.25,dy:0.79))
                let to=list.coordinate(withNormalizedOffset:CGVector(dx:0.25,dy:0.37))
                from.press(forDuration:0.05,thenDragTo:to,withVelocity:.slow,thenHoldForDuration:0.12)
            }
        }
        XCTAssertTrue(e.exists || e.waitForExistence(timeout:5),"missing \(name)",file:file,line:line)
        e.tap()
    }
    func save(_ name:String) {
        let capture=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        capture.name=name;capture.lifetime = .keepAlways;add(capture)
    }
    func expectHint(_ note:String,file:StaticString=#filePath,line:UInt=#line) {
        let label=element("nextKeys")
        let p=NSPredicate(format:"label CONTAINS %@",note)
        let e=XCTNSPredicateExpectation(predicate:p,object:label)
        XCTAssertEqual(XCTWaiter.wait(for:[e],timeout:3),.completed,"Expected \(note), saw \(label.label)",file:file,line:line)
    }
    func testLandscapeKeyboard() {
        XCUIDevice.shared.orientation = .landscapeLeft
        expectHint("C4")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout:7))
        save("landscape")
        tap("key62")
        expectHint("C4")
        tap("key60")
        expectHint("E4")
        tap("key64")
        expectHint("D4")
        save("played")
        tap("start")
        tap("reset")
        expectHint("C4")
    }
    func testFullPianoOnBothSides() {
        expectHint("C4")
        let pianoKeys = app.buttons.matching(NSPredicate(format:"identifier MATCHES %@", "key[0-9]+"))
        XCTAssertEqual(pianoKeys.count, 88)
        let start = element("key21").frame
        let end = element("key108").frame
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(window.width, window.height)
        XCTAssertLessThan(start.minX, window.width * 0.12)
        XCTAssertGreaterThan(end.maxX, window.width * 0.88)
        XCTAssertGreaterThan(start.minY, element("start").frame.maxY)
        XCTAssertEqual(start.maxY, end.maxY, accuracy:1)
        XCTAssertLessThan(window.maxY-end.maxY, 55)
        for (note,name) in [(21,"A0"),(22,"A♯0"),(106,"A♯7"),(108,"C8")] {
            tap("key\(note)")
            XCTAssertTrue(element("feedback").label.contains(name))
            expectHint("C4")
        }
        tap("reset")
        tap("左手")
        expectHint("C3")
        XCTAssertEqual(start,element("key21").frame)
        XCTAssertEqual(end,element("key108").frame)
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertEqual(pianoKeys.count, 88)
        let keyReady = XCTNSPredicateExpectation(predicate:NSPredicate(format:"hittable == true"),object:element("key108"))
        XCTAssertEqual(XCTWaiter.wait(for:[keyReady],timeout:4),.completed)
        XCTAssertTrue(element("key21").isHittable)
        tap("key108")
        XCTAssertTrue(element("feedback").label.contains("C8"))
        tap("key48")
        save("left-hand")
    }
    func testEveryScreenKeySendsItsOwnPitch() {
        expectHint("C4")
        let pitches=["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"]
        for midi in 21...108 {
            let key=element("key\(midi)")
            let name=pitches[midi%12]+String(midi/12-1)
            XCTAssertEqual(key.label,name)
            key.tap()
            let played=element("feedback").label
            XCTAssertTrue(played.contains(name),"Tapped \(name), got \(played)")
        }
    }
    func testLandscapeLaunch() {
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(element("key21").waitForExistence(timeout:10))
        // In a windowed iPad session XCTest can return the unrotated physical window.
        // Check that the keyboard itself spans the long edge, in either coordinate system.
        let window = app.windows.firstMatch.frame
        let low = element("key21").frame, high = element("key108").frame
        let longEdge = max(window.width, window.height)
        let along = max(abs(high.midX-low.midX), abs(high.midY-low.midY))
        let across = min(abs(high.midX-low.midX), abs(high.midY-low.midY))
        save("launch")
        XCTAssertGreaterThan(along, longEdge*0.78)
        XCTAssertLessThan(across, 2)
        XCUIDevice.shared.orientation = .landscapeLeft
    }
    func testWaitSummary() {
        tap("region")
        XCTAssertTrue(element("bar1").waitForExistence(timeout:5))
        XCTAssertTrue(element("bar1").isHittable)
        save("region")
        tap("bar1");tap("bar1");tap("applyRange")
        for key in [60,64,62,65] {tap("key\(key)")}
        XCTAssertTrue(element("retryAll").waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["100%"].exists)
        save("results");tap("retryAll");expectHint("C4")
    }
    func testPDFImportAndModify() {
        tap("import");tap("fixture-step.pdf");tap("scanStart")
        XCTAssertTrue(element("approveBar").waitForExistence(timeout:16))
        let engraved=XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS %@ AND value != %@","组音符","0 组音符"),object:element("reviewStatus"))
        XCTAssertEqual(XCTWaiter.wait(for:[engraved],timeout:10),.completed)
        save("review");tap("editKey60");tap("semitoneUp");tap("doneNote");tap("approveBar");tap("saveRevision")
        expectHint("C♯4")
        save("corrected")
        app.terminate();app.launch();expectHint("C♯4")
    }
    func testImageAndOriginalFallback() {
        tap("import");tap("fixture-mix.png");tap("scanStart")
        XCTAssertTrue(element("approveBar").waitForExistence(timeout:15))
        tap("approveBar");tap("saveRevision")
        expectHint("D4")
        tap("import");tap("fixture-tiny.png");tap("scanStart")
        XCTAssertTrue(element("scanFailure").waitForExistence(timeout:8))
        let original=element("originalOnly")
        XCTAssertTrue(original.waitForExistence(timeout:8))
        if !original.isHittable {app.swipeUp()}
        original.tap()
        XCTAssertTrue(element("关联乐谱").waitForExistence(timeout:6))
        tap("start");tap("start")
        tap("关联乐谱");tap("fixture-step.mxl");tap("transcribe")
        XCTAssertTrue(element("approveBar").waitForExistence(timeout:9))
        tap("approveBar");tap("saveRevision");expectHint("C4")
    }
    func testReplacementCancelAndReopen() {
        tap("import");tap("fixture-step.pdf");tap("scanStart")
        XCTAssertTrue(element("approveBar").waitForExistence(timeout:16))
        tap("editKey60");tap("semitoneUp");tap("doneNote");tap("approveBar");tap("saveRevision")
        expectHint("C♯4")
        if element("scoreMenu").exists {tap("scoreMenu");tap("查看原稿")}
        else {tap("原稿")}
        tap("sourceOptions");tap("关联 MusicXML 或 MXL");tap("fixture-step.mxl");tap("transcribe")
        XCTAssertTrue(element("关联并替换").waitForExistence(timeout:4))
        tap("取消")
        app.terminate();app.launch()
        expectHint("C♯4")
    }
    func testMetronomeAndPacedReview() {
        tap("settings")
        tap("standaloneClock");tap("6/8");tap("runClock")
        XCTAssertTrue(element("停止").waitForExistence(timeout:4))
        save("clock")
        tap("runClock");tap("关闭")
        tap("region");tap("bar1");tap("bar1");tap("applyRange")
        tap("跟节拍弹");tap("start")
        XCTAssertTrue(element("retryProblem").waitForExistence(timeout:13))
        save("missed")
        tap("retryProblem");expectHint("C4")
        XCTAssertTrue(element("tempo").label.contains("48"))
    }
    func testCalibrationAndTempo() {
        tap("tempo")
        tap("80")
        XCTAssertTrue(app.staticTexts["80 BPM"].exists)
        app.coordinate(withNormalizedOffset:CGVector(dx:0.14,dy:0.23)).tap()
        tap("settings")
        tap("calibration")
        tap("calibrationRun")
        XCTAssertTrue(element("calibrationTap").waitForExistence(timeout:5))
        XCTAssertTrue(element("calibrationTap").isHittable)
        XCTAssertTrue(element("calibrationRun").isHittable)
        save("calibration")
        tap("calibrationTap")
        tap("calibrationRun")
        tap("关闭")
    }
    func testSwitchHandsAndSettings() {
        expectHint("C4")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout:7))
        save("hands")
        tap("左手");expectHint("C3")
        tap("双手");expectHint("C4")
        tap("settings")
        XCTAssertTrue(app.navigationBars["练习设置"].waitForExistence(timeout:4))
        save("settings")
        tap("关闭")
        tap("inputs")
        XCTAssertTrue(element("bluetooth").waitForExistence(timeout:4))
        save("midi");tap("inputDone")
    }
}
