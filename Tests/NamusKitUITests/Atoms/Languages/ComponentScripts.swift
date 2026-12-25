import SwiftUI
import Testing
@testable import NamusKitUI

/// How the script tests check a view that holds words or numbers in Hindi, Tamil and Telugu: it draws inside its
/// frame, its numbers in the script's own digits, and its words whole. Each check draws the view it's given as it is:
/// a component as an app shows it, and a bare text inside the room the kit's views keep where words meet their edges
/// (`.textMarkRoom()`), as they hold it.
@MainActor
enum ComponentScripts {
    /// A narrow phone's width less its margins, in points: the atoms' fixture, ``ScriptRenderingTests/narrowWidth``.
    static let narrowWidth = ScriptRenderingTests.narrowWidth

    /// Checks, as ``ScriptRenderingTests/checkTitle(_:textSize:width:make:)`` does, that `title` shows whole in the
    /// view `make` builds around it, on a narrow phone at `textSize`.
    static func checkNarrowTitle(_ title: String, textSize: DynamicTypeSize, make: (Text) -> some View) throws {
        try ScriptRenderingTests.checkTitle(title, textSize: textSize, width: narrowWidth, make: make)
    }

    /// Checks that `view`, at `textSize` in `locale`, `width` points wide or at its ideal width, draws something and
    /// keeps it inside its own frame, and gives the drawing back; `name`, where a test gives one, says which drawing
    /// failed.
    @discardableResult
    static func expectInside(
        _ view: some View,
        textSize: DynamicTypeSize,
        locale: Locale = Locale(identifier: "en_IN"),
        width: CGFloat? = nil,
        _ name: String? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> ScriptDrawing.Drawn {
        let drawn = try ScriptDrawing.draw(view, textSize: textSize, locale: locale, width: width)
        #expect(drawn.pixels.isVisible(inside: drawn.frame), comment("draws", name), sourceLocation: sourceLocation)
        #expect(
            !drawn.overflows,
            comment("drawn outside its frame: \(drawn.reach)", name),
            sourceLocation: sourceLocation
        )
        return drawn
    }

    /// Whether `view` draws its numbers in `sample`'s own digits: drawn in the same language with Latin digits, which
    /// changes nothing else, it looks different. Another language is no baseline, as a view that also writes the kit's
    /// words would differ from it by its words alone, whatever its digits.
    static func drawsNativeDigits(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        width: CGFloat? = nil
    ) throws -> Bool {
        let native = try ScriptDrawing.draw(view, textSize: textSize, locale: sample.nativeDigits, width: width)
        let latin = try ScriptDrawing.draw(view, textSize: textSize, locale: sample.latinDigits, width: width)
        return ScriptDrawing.differ(native, latin)
    }

    /// Checks, as ``expectInside(_:textSize:locale:width:_:sourceLocation:)`` does, that `view` keeps inside its frame
    /// in `sample`'s language with the script's own digits, and that it draws its numbers in those digits
    /// (``drawsNativeDigits(_:sample:textSize:width:)``).
    static func expectNativeDigits(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        width: CGFloat? = nil,
        _ name: String? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        try expectInside(
            view,
            textSize: textSize,
            locale: sample.nativeDigits,
            width: width,
            name,
            sourceLocation: sourceLocation
        )
        let isNative = try drawsNativeDigits(view, sample: sample, textSize: textSize, width: width)
        #expect(isNative, comment("drawn in the script's digits", name), sourceLocation: sourceLocation)
    }

    /// How many times ``drawsNativeDigitsWhileCounting(_:sample:textSize:)`` draws its three drawings again, where a
    /// second turns during them. A try takes a small part of a second, so a second turns during every try only on a
    /// machine that draws three views more slowly than a second.
    nonisolated static let countingTries = 10

    /// Whether `view`, whose digits the system counts as it draws them, such as a running time's, draws them in
    /// `sample`'s own digits: drawn in the same language with Latin digits, just before and just after, it looks
    /// different. A time that counts one way never shows a second twice, so where the two drawings in Latin digits
    /// look alike, all three show the same second; where they don't, the three are drawn again, up to
    /// ``countingTries`` times. Nil where a second turned during every try.
    static func drawsNativeDigitsWhileCounting(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize
    ) throws -> Bool? {
        func drawn(_ locale: Locale) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(view, textSize: textSize, locale: locale)
        }
        for _ in 0..<countingTries {
            let before = try drawn(sample.latinDigits)
            let native = try drawn(sample.nativeDigits)
            let after = try drawn(sample.latinDigits)
            if !ScriptDrawing.differ(before, after) {
                return ScriptDrawing.differ(native, before)
            }
        }
        return nil
    }

    /// Checks, as ``expectNativeDigits(_:sample:textSize:width:_:sourceLocation:)`` does, a view whose digits the
    /// system counts as it draws them, such as a running time: it keeps inside its frame in `sample`'s language with
    /// the script's own digits, and draws its digits in them (``drawsNativeDigitsWhileCounting(_:sample:textSize:)``).
    static func expectNativeDigitsWhileCounting(
        _ view: some View,
        sample: ScriptSample,
        textSize: DynamicTypeSize,
        _ name: String? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        try expectInside(view, textSize: textSize, locale: sample.nativeDigits, name, sourceLocation: sourceLocation)
        let answer = try drawsNativeDigitsWhileCounting(view, sample: sample, textSize: textSize)
        let isNative = try #require(
            answer as Bool?,
            comment("a second turned during every try", name),
            sourceLocation: sourceLocation
        )
        #expect(isNative, comment("drawn in the script's digits", name), sourceLocation: sourceLocation)
    }

    /// A view's words drawn on one line, and wrapped in a space half as wide.
    struct Wrapped {
        /// The words on one line, at their ideal width.
        let line: ScriptDrawing.Drawn
        /// The words in a space half as wide, where they must wrap.
        let narrow: ScriptDrawing.Drawn
        /// How wide that space is, in points.
        let width: CGFloat
    }

    /// `view` drawn at `textSize` in `locale`: on one line at its ideal width, and in a space half as wide, where its
    /// words must wrap.
    static func drawnWrapped(_ view: some View, textSize: DynamicTypeSize, locale: Locale) throws -> Wrapped {
        let line = try ScriptDrawing.draw(view, textSize: textSize, locale: locale)
        let width = CGFloat(line.frame.width / ScriptDrawing.scale / 2)
        let narrow = try ScriptDrawing.draw(view, textSize: textSize, locale: locale, width: width)
        return Wrapped(line: line, narrow: narrow, width: width)
    }

    /// Checks that `view`'s words show whole in a space half as wide as they take on one line: they wrap there, keep
    /// their ink (``ScriptDrawing/keepsInk(_:of:)``), and stay inside the frame; and gives the drawings back.
    @discardableResult
    static func expectWhole(
        _ view: some View,
        textSize: DynamicTypeSize,
        locale: Locale,
        _ name: String? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Wrapped {
        let drawn = try drawnWrapped(view, textSize: textSize, locale: locale)
        let narrow = drawn.narrow
        #expect(narrow.pixels.isVisible(inside: narrow.frame), comment("draws", name), sourceLocation: sourceLocation)
        #expect(
            !narrow.overflows,
            comment("drawn outside its frame: \(narrow.reach)", name),
            sourceLocation: sourceLocation
        )
        #expect(
            narrow.frame.height > drawn.line.frame.height,
            comment("wraps in \(drawn.width) points", name),
            sourceLocation: sourceLocation
        )
        #expect(
            ScriptDrawing.keepsInk(narrow.pixels.ink, of: drawn.line.pixels.ink),
            comment("cut short in \(drawn.width) points", name),
            sourceLocation: sourceLocation
        )
        return drawn
    }

    /// `problem`, after the `name` of the drawing it was found in where a test gives one.
    private nonisolated static func comment(_ problem: String, _ name: String?) -> Comment {
        Comment(rawValue: name.map { "\($0): \(problem)" } ?? problem)
    }
}
