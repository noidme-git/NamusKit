import SwiftUI
import Testing
@testable import NamusKitUI

/// The controls over the app's camera preview: close and the flash along the top, the time a video has recorded, the
/// last captures, and the shutter with the button that flips the camera; each a part of its own, named.
@MainActor
struct CaptureControlsTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = CaptureControlsLook

    static let recent = (0..<4).map { GalleryItem(id: "capture-\($0)", image: ImageReference(id: "capture-\($0)")) }

    static func controls(
        isRecording: Bool = false,
        flash: FlashMode? = .automatic,
        recent: [GalleryItem] = recent,
        onFlip: (() -> Void)? = {},
        onClose: (() -> Void)? = {}
    ) -> some View {
        CaptureControls(
            isRecording: .constant(isRecording),
            recordingStartedAt: isRecording ? Date(timeIntervalSinceReferenceDate: 0) : nil,
            flash: flash.map { .constant($0) },
            recent: recent,
            onPhoto: {},
            onVideoStart: {},
            onVideoStop: {},
            onFlip: onFlip,
            onOpenRecent: { _ in },
            onClose: onClose,
            preview: { Color.gray }
        )
        .frame(width: 390, height: 700)
    }

    @Test("The flash moves off, on, automatic and off again, each with a symbol of its own")
    func flashCycle() {
        #expect(Look.next(after: .off) == .on)
        #expect(Look.next(after: .on) == .automatic)
        #expect(Look.next(after: .automatic) == .off)
        let symbols = Set(FlashMode.allCases.map(Look.symbol(of:)))
        #expect(symbols.count == FlashMode.allCases.count, "the mode shows by its symbol, never colour alone")
    }

    @Test("VoiceOver reads the flash by its name, with its mode as the value")
    func flashReading() {
        #expect(Look.flashAccessibility(.off).value?.spokenEnglish == "Off")
        #expect(Look.flashAccessibility(.on).value?.spokenEnglish == "On")
        #expect(Look.flashAccessibility(.automatic).value?.spokenEnglish == "Auto")
        #expect(String(localized: Look.flashWords) == "Flash")
    }

    @Test("A tap on the flash moves it on and writes the mode it chose")
    func flashChosen() {
        let log = ComponentLog()
        let flash = HeldValue(FlashMode.off)
        Look.cycleFlash(flash.binding, events: CaptureControlsEvents(log: log.log))
        Look.cycleFlash(flash.binding, events: CaptureControlsEvents(log: log.log))
        #expect(flash.value == .automatic)
        #expect(log.written == [Written(.info, "flashChosen mode=on"), Written(.info, "flashChosen mode=automatic")])
    }

    @Test("Close, flip and a recent capture are written, then run the app's own")
    func actions() {
        let log = ComponentLog()
        let events = CaptureControlsEvents(log: log.log)
        var runs: [String] = []
        Look.close(events: events) { runs.append("close") }
        Look.flip(events: events) { runs.append("flip") }
        Look.openRecent(2, in: Self.recent, events: events) { runs.append("recent \($0)") }
        #expect(runs == ["close", "flip", "recent capture-2"])
        #expect(log.written == [
            Written(.info, "closeTapped"), Written(.info, "flipTapped"), Written(.info, "recentOpened index=2")
        ])
    }

    /// A position handed to the app opened the wrong capture, or none, once a new one landed at the front.
    @Test("A capture opens by its identifier, never its place, and a tap past the captures opens nothing")
    func recentOpensByIdentifier() {
        let log = ComponentLog()
        let events = CaptureControlsEvents(log: log.log)
        var opened: [GalleryItem.ID] = []
        Look.openRecent(0, in: Self.recent, events: events) { opened.append($0) }
        Look.openRecent(Self.recent.count, in: Self.recent, events: events) { opened.append($0) }
        #expect(opened == ["capture-0"])
        #expect(log.written == [Written(.info, "recentOpened index=0")], "its place, never its identifier")
    }

    @Test("It writes that it shows, and that it's gone")
    func shownAndDismissed() {
        let log = ComponentLog()
        let stage = Stage(Shown(isShown: true) { Self.controls().log(log.log) })
        stage.show(Shown(isShown: false) { Self.controls().log(log.log) })
        let own = log.sink.entries.filter { $0.category == CaptureControlsEvents.category }.map(Written.init)
        #expect(own == [Written(.notice, "shown"), Written(.notice, "dismissed")])
    }

    @Test("Each part is named: close, the flash, the shutter, flip, and the recent captures")
    func partsNamed() {
        let drawn = AppliedAccessibilityReading.values(in: Self.controls())
        #expect(drawn.contains(Look.flashAccessibility(.automatic)))
        #expect(drawn.contains(ShutterButtonLook.accessibility(isRecording: false, isEnabled: true)))
        let names = drawn.compactMap { $0.label.words?.english ?? $0.spokenGivenLabel }
        #expect(names.contains("Close"))
        #expect(names.contains("Flip"))
        let photos = drawn.count { $0.traits.contains(.isButton) && $0.label.words?.english == "Photo" }
        #expect(photos == Self.recent.count, "a button for each recent capture")
    }

    @Test("A part the app doesn't give isn't drawn")
    func partsOnlyWhereGiven() {
        let bareControls = Self.controls(flash: nil, recent: [], onFlip: nil, onClose: nil)
        let bare = AppliedAccessibilityReading.values(in: bareControls)
        #expect(!bare.contains { $0.value != nil && $0 == Look.flashAccessibility(.automatic) })
        let names = bare.compactMap { $0.label.words?.english ?? $0.spokenGivenLabel }
        #expect(names.contains("Take photo"), "the names are read")
        #expect(!names.contains("Close") && !names.contains("Flip"))
        let shutter = ShutterButtonLook.accessibility(isRecording: false, isEnabled: true)
        #expect(bare.contains(shutter), "the shutter stays")
    }

    @Test("While a video records, the time recorded shows, marked as updating often: read on focus, never each tick")
    func recordingTime() {
        let idle = AppliedAccessibilityReading.values(in: Self.controls())
        let recording = AppliedAccessibilityReading.values(in: Self.controls(isRecording: true))
        #expect(recording.count > idle.count, "the time recorded")
        #expect(!idle.contains { $0.traits.contains(.updatesFrequently) })
        #expect(recording.contains { $0.traits.contains(.updatesFrequently) }, "VoiceOver reads it when it's focused")
    }

    @Test(
        "It draws whole in every theme, its parts mirrored in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.controls(isRecording: true).padding(20),
            width: 430,
            height: 740,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CaptureControls(
                isRecording: .constant(true),
                recordingStartedAt: Date(timeIntervalSinceReferenceDate: 0),
                flash: .constant(.on),
                recent: Self.recent,
                onPhoto: {},
                onVideoStart: {},
                onVideoStop: {},
                onFlip: {},
                onOpenRecent: { _ in },
                onClose: {},
                preview: { Color.gray }
            )
            .frame(height: 640),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
