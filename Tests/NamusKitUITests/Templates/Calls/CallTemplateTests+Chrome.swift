import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The call template's chrome: what shows it, hides it and keeps it, through the rules the template keeps and through
/// the stage's "Show Controls", activated as Voice Control does; and the room its header and controls share on a short
/// screen.
extension CallTemplateTests {
    @Test("Show Controls brings the chrome back and keeps it, with no wait, until a touch starts the wait again")
    func chromeKeptUntilTouched() {
        var chrome = CallTemplateLook.Chrome()
        chrome.idled()
        #expect(!chrome.isShown)
        chrome.take(.showControls)
        #expect(chrome.isShown)
        #expect(chrome.isKept)
        #expect(!chrome.waits(hides: true))
        chrome.touched()
        #expect(!chrome.isKept)
        #expect(chrome.waits(hides: true))
        #expect(!chrome.waits(hides: false), "nothing waits on a call that doesn't hide its chrome")
    }

    @Test("A tap on the call hides shown chrome at once and brings hidden chrome back, and ends a keep, as a touch")
    func chromeTapped() {
        var chrome = CallTemplateLook.Chrome()
        chrome.take(.tap)
        #expect(!chrome.isShown, "shown, a tap hides it at once")
        chrome.take(.tap)
        #expect(chrome.isShown, "hidden, a tap brings it back")
        #expect(chrome.waits(hides: true))
        chrome.take(.showControls)
        chrome.take(.tap)
        #expect(!chrome.isShown)
        #expect(!chrome.isKept, "the tap was a touch")
        chrome.take(.tap)
        #expect(chrome.waits(hides: true))
    }

    @Test("A touch on the header or the controls starts the chrome's wait again; a change of phase shows it")
    func chromeTouched() {
        var chrome = CallTemplateLook.Chrome()
        let before = CallTemplateLook.ChromeWait(hides: true, chrome: chrome)
        chrome.touched()
        #expect(CallTemplateLook.ChromeWait(hides: true, chrome: chrome) != before, "a new wait")
        chrome.idled()
        chrome.show()
        #expect(chrome.isShown)
    }

    @Test("Hidden chrome comes back from Show Controls on a call with no stage and no corner, as from a tap anywhere")
    func hiddenChromeComesBack() async throws {
        let clock = ManualClock()
        let drawn = DrawnAccessibility(
            CallTemplate(phase: .connected, chromeHidesAfter: .seconds(5)) {
                Text(verbatim: "End")
            } background: {
                Color.gray
            } header: {
                Text(verbatim: "Asha Rao")
            }
            .frame(width: 390, height: 844)
            .environment(\.viewClock, ViewClock(clock))
        )
        // A shown bar is a container, as the frame is, so the bars are counted while hidden.
        func hiddenBars() -> Int {
            drawn.applied.filter { $0 == TemplateStageLook.chrome(isShown: false) }.count
        }
        func showControls() -> ViewAccessibility? {
            drawn.applied.first { AccessibilityWords($0).label == "Show Controls" }
        }
        #expect(hiddenBars() == 0)
        #expect(showControls()?.isHidden != false, "nothing to bring back while the chrome shows")
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        drawn.draw()
        #expect(hiddenBars() == 2, "untouched, the header and the controls hide")
        #expect(showControls()?.isHidden == false)
        try drawn.activate { AccessibilityWords($0).label == "Show Controls" }
        await settle()
        drawn.draw()
        #expect(hiddenBars() == 0, "Show Controls brings both back")
        #expect(showControls()?.isHidden == true)
    }

    @Test("Show Controls, activated without a touch as Voice Control and Full Keyboard Access do, keeps the chrome")
    func showControlsKeepsTheChrome() async throws {
        let clock = ManualClock()
        let drawn = DrawnAccessibility(
            CallTemplate(phase: .connected, chromeHidesAfter: .seconds(5)) {
                Text(verbatim: "End")
            } background: {
                Color.gray
            } header: {
                Text(verbatim: "Asha Rao")
            }
            .frame(width: 390, height: 844)
            .environment(\.viewClock, ViewClock(clock))
        )
        func hiddenBars() -> Int {
            drawn.applied.filter { $0 == TemplateStageLook.chrome(isShown: false) }.count
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        drawn.draw()
        #expect(hiddenBars() == 2, "untouched, the header and the controls hide")
        try drawn.activate { AccessibilityWords($0).label == "Show Controls" }
        await settle()
        drawn.draw()
        await settle()
        #expect(clock.sleeperCount == 0, "no wait runs while the chrome is kept")
        clock.advance(by: .seconds(6))
        await settle()
        drawn.draw()
        #expect(hiddenBars() == 0, "past the idle time, the header and the controls are still there")
    }

    /// At the largest text size a voice call's header and its two rows of controls were taller than a phone's screen
    /// together, so the controls' last row drew past its foot.
    @Test("A header taller than the room the controls leave scrolls in that room, so the controls show whole")
    func headerYields() throws {
        let call = CallTemplate(phase: .connected) {
            Color(ComponentDirection.blue).frame(height: 300)
        } header: {
            Color(ComponentDirection.red).frame(height: 400)
        }
        .frame(width: 390, height: 640)
        let pixels = try TemplateDrawing.draw(call)
        let controls = try #require(pixels.rowSpan(showing: ComponentDirection.blue))
        #expect(controls.count == 300, "the controls, whole: \(controls)")
        #expect(controls.upperBound < 640, "on the screen: \(controls)")
        let header = try #require(pixels.rowSpan(showing: ComponentDirection.red))
        #expect(header.upperBound < controls.lowerBound, "the header, in the room above them: \(header)")
    }

    /// Words that can be cut short let a header squeeze into the room, so it never scrolled, and its words ended in
    /// an ellipsis, as a voice call's "End-to-end encrypted" did at the largest text size.
    @Test("A header that would be cut short to fit the room scrolls in it whole: its foot lies past the room")
    func headerScrollsWhole() throws {
        let call = CallTemplate(phase: .connected) {
            Color(ComponentDirection.blue).frame(height: 300)
        } header: {
            VStack(spacing: 0) {
                Text(verbatim: String(repeating: "Asha Rao ", count: 200))
                Color(ComponentDirection.red).frame(height: 20)
            }
        }
        .frame(width: 390, height: 640)
        let pixels = try TemplateDrawing.draw(call)
        let controls = try #require(pixels.rowSpan(showing: ComponentDirection.blue))
        #expect(controls.count == 300, "the controls, whole: \(controls)")
        let foot = pixels.rowSpan(showing: ComponentDirection.red)
        #expect(foot == nil, "the header's foot, squeezed into the room: \(String(describing: foot))")
    }

    /// The header took all the room the controls left, though the notices, which stay as the chrome hides, sat in it
    /// too: a reconnecting call's "Poor connection" pushed the controls 8 points past a phone's foot at the largest
    /// text size.
    @Test("The notices keep their room whole: the header yields it too, so the controls show whole")
    func noticesKeepTheirRoom() throws {
        let notice = SRGBColor(red: 0, green: 255, blue: 0)
        let call = CallTemplate(phase: .reconnecting) {
            Color(ComponentDirection.blue).frame(height: 300)
        } header: {
            Color(ComponentDirection.red).frame(height: 200)
        } notices: {
            Color(notice).frame(height: 150)
        }
        .frame(width: 390, height: 640)
        let pixels = try TemplateDrawing.draw(call)
        let controls = try #require(pixels.rowSpan(showing: ComponentDirection.blue))
        #expect(controls.count == 300, "the controls, whole: \(controls)")
        #expect(controls.upperBound < 640, "on the screen: \(controls)")
        let notices = try #require(pixels.rowSpan(showing: notice))
        #expect(notices.count == 150, "the notices, whole: \(notices)")
        #expect(notices.upperBound < controls.lowerBound, "the notices, over the controls: \(notices)")
        let header = try #require(pixels.rowSpan(showing: ComponentDirection.red))
        #expect(header.upperBound < notices.lowerBound, "the header, in the room over the notices: \(header)")
    }
}
