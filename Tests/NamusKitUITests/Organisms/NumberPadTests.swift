import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct NumberPadTests {
    static let english = Locale(identifier: "en")

    @Test("Digits add up to the length; delete takes the last; biometrics runs the app's; no digit is logged")
    func press() {
        let log = ComponentLog()
        let events = NumberPadEvents(log: log.log)
        let code = HeldValue("")
        for digit in [4, 8, 2, 9, 1] {
            NumberPadLook.press(.digit(digit), code: code.binding, length: 4, events: events, onBiometrics: nil)
        }
        #expect(code.value == "4829")
        NumberPadLook.press(.digit(12), code: HeldValue("").binding, length: 4, events: events, onBiometrics: nil)
        NumberPadLook.press(.delete, code: code.binding, length: 4, events: events, onBiometrics: nil)
        #expect(code.value == "482")
        let empty = HeldValue("")
        NumberPadLook.press(.delete, code: empty.binding, length: 4, events: events, onBiometrics: nil)
        #expect(empty.value.isEmpty)
        var unlocked = 0
        NumberPadLook.press(.biometrics, code: code.binding, length: 4, events: events) { unlocked += 1 }
        #expect(unlocked == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "deleteTapped"),
            LogCoverageTests.Written(.info, "deleteTapped"),
            LogCoverageTests.Written(.info, "biometricsTapped")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("48") })
    }

    @Test("How many digits are entered is written as it changes, and the code completed once, as it reaches the length")
    func counts() {
        let log = ComponentLog()
        let events = NumberPadEvents(log: log.log)
        NumberPadLook.countChanged(from: 5, to: 6, length: 6, events: events)
        NumberPadLook.countChanged(from: 6, to: 5, length: 6, events: events)
        NumberPadLook.countChanged(from: 5, to: 0, length: 6, events: events)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "entered count=6"),
            LogCoverageTests.Written(.info, "completed"),
            LogCoverageTests.Written(.debug, "entered count=5"),
            LogCoverageTests.Written(.debug, "entered count=0")
        ])
    }

    @Test("A refused code is written at warning and announced")
    func rejected() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        NumberPadLook.rejected(
            events: NumberPadEvents(log: log.log),
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        )
        #expect(heard.words == ["Passcode not accepted"])
        #expect(log.written == [LogCoverageTests.Written(.warning, "rejected")])
    }

    /// A pad under an announcer that `heard` hears.
    static func pad(rejections: Int, lockedUntil: Date?, heard: HeardAnnouncements) -> some View {
        NumberPad(code: .constant("1234"), length: 4, rejections: rejections, lockedUntil: lockedUntil)
            .environment(\.announcer, Announcer { heard.announce($0) })
            .environment(\.locale, Self.english)
    }

    @Test("Drawn under the announcer, a pad the app refuses announces it, and one it locks says there were too many")
    func announcesAsDrawn() {
        let heard = HeardAnnouncements()
        let end = Date.now.addingTimeInterval(300)
        let stage = Stage(Self.pad(rejections: 0, lockedUntil: nil, heard: heard))
        stage.show(Self.pad(rejections: 1, lockedUntil: nil, heard: heard))
        stage.show(Self.pad(rejections: 1, lockedUntil: end, heard: heard))
        #expect(heard.words == ["Passcode not accepted", "Too many attempts"])
    }

    @Test("Two codes refused in a row are each announced; a count set back to 0 announces nothing")
    func refusedTwice() {
        let heard = HeardAnnouncements()
        let stage = Stage(Self.pad(rejections: 0, lockedUntil: nil, heard: heard))
        stage.show(Self.pad(rejections: 1, lockedUntil: nil, heard: heard))
        stage.show(Self.pad(rejections: 2, lockedUntil: nil, heard: heard))
        stage.show(Self.pad(rejections: 0, lockedUntil: nil, heard: heard))
        #expect(heard.words == ["Passcode not accepted", "Passcode not accepted"])
        #expect(NumberPadLook.isRefusal(from: 1, to: 2))
        #expect(!NumberPadLook.isRefusal(from: 2, to: 0))
        #expect(!NumberPadLook.isRefusal(from: 2, to: 2))
    }

    @Test("A pad that appears already locked says there were too many; one whose lockout is over says nothing")
    func appearsLocked() {
        let heard = HeardAnnouncements()
        _ = Stage(Self.pad(rejections: 0, lockedUntil: Date.now.addingTimeInterval(300), heard: heard))
        #expect(heard.words == ["Too many attempts"])
        let unlocked = HeardAnnouncements()
        _ = Stage(Self.pad(rejections: 0, lockedUntil: Date.now.addingTimeInterval(-60), heard: unlocked))
        _ = Stage(Self.pad(rejections: 0, lockedUntil: nil, heard: unlocked))
        #expect(unlocked.words.isEmpty)
    }

    @Test("The keys wait until the lockout's end and come back at it")
    func lockout() {
        let end = Date(timeIntervalSince1970: 1_000)
        #expect(NumberPadLook.isLocked(until: end, at: Date(timeIntervalSince1970: 999)))
        #expect(!NumberPadLook.isLocked(until: end, at: end))
        #expect(!NumberPadLook.isLocked(until: end, at: end.addingTimeInterval(1)))
        #expect(!NumberPadLook.isLocked(until: nil, at: end))
        #expect(NumberPadLook.lockoutAccessibility.englishLabel == "Try again in")
    }

    /// The end of a five-minute lockout went by in silence: its words left with the lines, and only the app's own
    /// change of the lockout was announced.
    @Test("As drawn, a pad whose lockout has run out says \"Try again now\" once, and shows no lockout")
    func lockoutEnds() {
        let heard = HeardAnnouncements()
        let stage = Stage(Self.pad(rejections: 0, lockedUntil: Date.now.addingTimeInterval(300), heard: heard))
        // Drawn again at a time past the end, as its timeline draws it there, then once more.
        let ended = Date.now.addingTimeInterval(-60)
        stage.show(Self.pad(rejections: 0, lockedUntil: ended, heard: heard))
        stage.show(Self.pad(rejections: 0, lockedUntil: ended, heard: heard))
        #expect(heard.words == ["Too many attempts", "Try again now"])
        let pad = NumberPad(code: .constant(""), lockedUntil: ended)
        #expect(!AppliedAccessibilityReading.values(in: pad).contains(NumberPadLook.lockoutAccessibility))
    }

    @Test("The keys locking and coming back are each written and announced; a pad that appears unlocked says nothing")
    func lockChanges() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func change(from wasLocked: Bool, to isLocked: Bool) {
            NumberPadLook.lockChanged(
                from: wasLocked,
                to: isLocked,
                events: NumberPadEvents(log: log.log),
                locale: Self.english,
                announcer: Announcer { heard.announce($0) }
            )
        }
        // Appears unlocked, appears locked, runs out at its end, locks again.
        change(from: false, to: false)
        change(from: true, to: true)
        change(from: true, to: false)
        change(from: false, to: true)
        #expect(heard.words == ["Too many attempts", "Try again now", "Too many attempts"])
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "lockChanged isLocked=true"),
            LogCoverageTests.Written(.debug, "lockChanged isLocked=false"),
            LogCoverageTests.Written(.debug, "lockChanged isLocked=true")
        ])
    }

    @Test("A locked pad redraws as it appears and at the lockout's end; an unlocked one only as it appears")
    func lockSchedule() {
        let start = Date(timeIntervalSince1970: 1_000)
        let end = start.addingTimeInterval(300)
        #expect(NumberPadLockSchedule(end: end).entries(from: start, mode: .normal) == [start, end])
        #expect(NumberPadLockSchedule(end: start).entries(from: start, mode: .normal) == [start])
        #expect(NumberPadLockSchedule(end: nil).entries(from: start, mode: .normal) == [start])
    }

    @Test("As drawn, a pad locked until later shows the lockout's countdown, read as \"Try again in\"")
    func drawsLockout() {
        let locked = NumberPad(code: .constant(""), lockedUntil: Date.now.addingTimeInterval(300))
        let unlocked = NumberPad(code: .constant(""))
        #expect(AppliedAccessibilityReading.values(in: locked).contains(NumberPadLook.lockoutAccessibility))
        #expect(!AppliedAccessibilityReading.values(in: unlocked).contains(NumberPadLook.lockoutAccessibility))
    }

    @Test("A refused code shakes the dots, settling back; where motion is reduced they fade instead and don't move")
    func shake() {
        let offsets = NumberPadLook.shakeOffsets(distance: 8)
        #expect(offsets.last == 0)
        #expect(offsets.map(abs).max() == 8)
        #expect(NumberPadLook.shakeOffsets(distance: 0).allSatisfy { $0 == 0 })
        #expect(NumberPadLook.fadeOpacities(isReduced: true, floor: 0.5) == [0.5, 1])
        #expect(NumberPadLook.fadeOpacities(isReduced: false, floor: 0.5) == [1])
    }

    @Test("The shake and the fade take the theme's pace: a calm theme's is quicker than a lively one's")
    func pace() {
        let steps = Double(NumberPadLook.shakeShape.count)
        for motion in Theme.MotionStyle.allCases {
            #expect(abs(NumberPadLook.shakeStep(motion) * steps - motion.duration(.standard)) < 1e-9, "\(motion)")
            #expect(NumberPadLook.fadeStep(motion) == motion.duration(.standard), "\(motion)")
        }
        #expect(NumberPadLook.shakeStep(.calm) < NumberPadLook.shakeStep(.expressive))
    }

    @Test("Keys take the theme's side where there's room, shrink to fit four rows of three, never below the minimum")
    func keySide() {
        #expect(NumberPadLook.keySide(preferred: 80, spacing: 16, width: nil, height: nil) == 80)
        #expect(NumberPadLook.keySide(preferred: 80, spacing: 16, width: 400, height: 600) == 80)
        // A narrow phone in a comfortable theme: 100-point keys 20 apart would be 340 wide.
        let narrow = NumberPadLook.keySide(preferred: 100, spacing: 20, width: 288, height: nil)
        #expect(abs(NumberPadLook.gridSize(side: narrow, spacing: 20).width - 288) < 1e-9)
        let short = NumberPadLook.keySide(preferred: 100, spacing: 20, width: nil, height: 380)
        #expect(abs(NumberPadLook.gridSize(side: short, spacing: 20).height - 380) < 1e-9)
        #expect(NumberPadLook.keySide(preferred: 100, spacing: 20, width: 100, height: nil) == HitArea.minimumSize)
    }

    @Test("Keys carry a phone keypad's letters, 2 to 9")
    func letters() {
        #expect(NumberPadLook.letters(2) == "ABC")
        #expect(NumberPadLook.letters(7) == "PQRS")
        #expect(NumberPadLook.letters(0) == nil)
        #expect(NumberPadLook.letters(1) == nil)
    }

    @Test("VoiceOver reads the dots as how many digits are entered, never the digits; each key by its digit")
    func spokenWords() {
        let dots = NumberPadLook.dotsAccessibility(count: 2, length: 6)
        #expect(dots.element == .ignoringParts)
        #expect(dots.englishLabel == "Passcode")
        #expect(dots.englishValue == "2 of 6 digits entered")
        #expect(NumberPadLook.dotsAccessibility(count: 9, length: 6).englishValue == "6 of 6 digits entered")
        let key = NumberPadLook.keyAccessibility(7)
        #expect(key.englishLabel == "7")
        #expect(key.inputLabels.map(\.english) == ["7"])
        #expect(key.showsLargeContentViewer)
        #expect(BuiltStrings.string(NumberPadLook.deleteWords, in: Self.english) == "Delete digit")
        #expect(BuiltStrings.string(NumberPadLook.biometricsWords(.touchID), in: Self.english) == "Use Touch ID")
        #expect(NumberPadLook.biometricsSymbol(.faceID) == "faceid")
    }

    @Test("As drawn, every key is a kit button, taking the keyboard's focus ring and taps over the minimum area")
    func keys() {
        let applied = AppliedAccessibilityReading.values(in: NumberPad(code: .constant("")) {})
        // Ten digits, delete and biometrics.
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 12)
        #expect(applied.filter(\.showsLargeContentViewer).count >= 10)
    }

    /// Hindi, Tamil and Telugu read "1 of 6 digits entered" with the words for several digits.
    @Test(
        "How many digits are entered takes each language's form for one and for several, its numbers in its order",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            ("en", "1 of 6 digits entered", "2 of 6 digits entered"),
            ("hi", "6 में से 1 अंक दर्ज किया गया", "6 में से 2 अंक दर्ज किए गए"),
            ("ta", "6-இல் 1 இலக்கம் உள்ளிடப்பட்டது", "6-இல் 2 இலக்கங்கள் உள்ளிடப்பட்டன"),
            ("te", "6 లో 1 అంకె నమోదు చేశారు", "6 లో 2 అంకెలు నమోదు చేశారు")
        ]
    )
    func entered(language: String, one: String, several: String) throws {
        let locale = try #require(BuiltStrings.languages[language])
        #expect(BuiltStrings.string(NumberPadLook.enteredWords(1, of: 6), in: locale) == one)
        #expect(BuiltStrings.string(NumberPadLook.enteredWords(2, of: 6), in: locale) == several)
    }

}

// How the pad is drawn: in every theme and both directions, on a narrow phone, and in each script's digits.
extension NumberPadTests {
    @Test(
        "The keys lay out as a phone's keypad in every theme and both directions, inside the frame",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            NumberPad(code: .constant("12")) {},
            width: 300,
            height: 460,
            family: family,
            direction: direction
        )
    }

    /// The columns `pixels` draws anything in, within `rows`, first to last.
    static func drawnColumns(of pixels: Pixels, in rows: ClosedRange<Int>) throws -> ClosedRange<Int> {
        let columns = (0..<pixels.width).filter { column in
            rows.contains { pixels.colour(column: column, row: $0).alpha > 0 }
        }
        return try #require(columns.first)...(try #require(columns.last))
    }

    /// How much `pixels` draws in `rows`, in the first and in the last `share` of `columns`.
    static func inkAtSides(
        of pixels: Pixels,
        rows: ClosedRange<Int>,
        columns: ClosedRange<Int>,
        share: Double
    ) -> (left: Int, right: Int) {
        let width = Int(Double(columns.count) * share)
        func ink(from left: Int) -> Int {
            pixels.ink(inside: PixelFrame(left: left, top: rows.lowerBound, width: width, height: rows.count))
        }
        return (ink(from: columns.lowerBound), ink(from: columns.upperBound + 1 - width))
    }

    @Test(
        "The dots and keys run left to right in both directions: the first dot fills first, delete is at the right",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leftToRight(family: Theme.Family, direction: LayoutDirection) throws {
        // One digit of six entered, and no biometrics key, so the bottom row is a space, 0 and delete.
        let pixels = try ComponentDirection.draw(NumberPad(code: .constant("1")), in: family, direction: direction)
        let drawn = Set(pixels.visibleRows)
        let top = try #require(drawn.min())
        let bottom = try #require(drawn.max())
        // The dots are the first band of rows drawn, down to the space above the keys.
        let dotRows = top...(try #require((top...bottom).first { !drawn.contains($0) }) - 1)
        let dotColumns = try Self.drawnColumns(of: pixels, in: dotRows)
        let dots = Self.inkAtSides(of: pixels, rows: dotRows, columns: dotColumns, share: 1.0 / 6)
        #expect(dots.left > dots.right, "\(family), \(direction): the filled dot is the leftmost")
        // The bottom of the last row of keys, across the keys' width: a space at the left, delete at the right.
        let keyRows = (bottom - (bottom - top) * 15 / 100)...bottom
        let keyColumns = try Self.drawnColumns(of: pixels, in: top...bottom)
        let keys = Self.inkAtSides(of: pixels, rows: keyRows, columns: keyColumns, share: 0.25)
        #expect(keys.right > keys.left, "\(family), \(direction): delete is at the bottom right")
    }

    @Test("The pad fits a narrow phone's width in every theme, its keys smaller where the theme's would be too wide",
          arguments: Theme.Family.allCases)
    func fitsNarrow(family: Theme.Family) throws {
        try ComponentDirection.expectDraws(
            NumberPad(code: .constant("12")) {},
            width: ComponentScripts.narrowWidth,
            height: 460,
            family: family,
            direction: .leftToRight
        )
    }

    @Test("Keys keep their size, so the pad fits a narrow phone at the largest text size, in each script's digits",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            NumberPad(code: .constant("12")) {},
            textSize: .accessibility5,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
