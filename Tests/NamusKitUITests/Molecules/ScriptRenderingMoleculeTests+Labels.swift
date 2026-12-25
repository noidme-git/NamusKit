import SwiftUI
import Testing
@testable import NamusKitUI

/// The molecules that hold a word or a number in a part of their own, an avatar, a step marker, a badge, a chip and a
/// code's box, drawn in Hindi, Tamil and Telugu, and with the digits those languages write in, at the default text size
/// and the largest: what they draw stays inside their frame, numbers are drawn in the script's own digits, and words
/// and numbers aren't cut short or drawn over the view's other parts.
extension ScriptRenderingMoleculeTests {
    @Test(
        "An avatar's initials stay inside its circle, whole",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func avatarInitials(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let initials = AvatarLook.initials(from: sample.name)
        #expect(!initials.isEmpty, "the name has initials to draw")
        let textScale: CGFloat = textSize.isAccessibilitySize ? 2 : 1
        for size in [Avatar.Size.small, .medium, .extraLarge] {
            let drawn = try ScriptDrawing.draw(Avatar(sample.name, size: size), textSize: textSize)
            #expect(drawn.pixels.isVisible(inside: drawn.frame))
            #expect(!drawn.overflows, "\(size): \(drawn.reach)")
            let diameter = size.diameter(density: .regular, textScale: textScale)
            func mark(_ text: String) throws -> ScriptDrawing.Drawn {
                let mark = AvatarMark(initials: text, systemImage: nil, diameter: diameter)
                return try ScriptDrawing.draw(mark.frame(width: diameter, height: diameter), textSize: textSize)
            }
            #expect(ScriptDrawing.differ(try mark(initials), try mark(initials + "W")), "cut short in \(size)")
        }
    }

    @Test(
        "A step marker's number is drawn in the script's own digits, whole and inside the marker",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func stepMarkerNumbers(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        #expect(7.formatted(.number.locale(sample.nativeDigits)) == sample.seven, "the locale writes its own digits")
        func drawn(_ number: Int, locale: Locale) throws -> ScriptDrawing.Drawn {
            try ScriptDrawing.draw(StepMarker(status: .current, number: number), textSize: textSize, locale: locale)
        }
        for number in [7, 12, 99] {
            let native = try drawn(number, locale: sample.nativeDigits)
            #expect(!native.overflows, "\(number): \(native.reach)")
            // One digit more after the number: alike only if the number already ended in an ellipsis.
            let longer = try drawn(number * 10 + 1, locale: sample.nativeDigits)
            #expect(ScriptDrawing.differ(native, longer), "\(number) is cut short")
            let latin = try drawn(number, locale: sample.latinDigits)
            #expect(ScriptDrawing.differ(native, latin), "\(number) is drawn in the script's digits")
        }
    }

    @Test(
        "A badge's count is drawn in the script's own digits, and it and its words stay inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func badges(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let badges: [(String, Badge)] = [
            ("count", Badge(count: 7)),
            ("overflow", Badge(count: 1_000)),
            ("label", Badge(Text(verbatim: sample.label)))
        ]
        for (name, badge) in badges {
            let drawn = try ScriptDrawing.draw(badge, textSize: textSize, locale: sample.nativeDigits)
            #expect(drawn.pixels.isVisible(inside: drawn.frame), "\(name)")
            #expect(!drawn.overflows, "\(name): \(drawn.reach)")
        }
        for (name, badge) in badges.prefix(2) {
            let native = try ScriptDrawing.draw(badge, textSize: textSize, locale: sample.nativeDigits)
            let latin = try ScriptDrawing.draw(badge, textSize: textSize, locale: sample.latinDigits)
            #expect(ScriptDrawing.differ(native, latin), "\(name) is drawn in the script's digits")
        }
    }

    /// A badge's words take one line at the default sizes, so labels line up; at accessibility sizes they take as
    /// many lines as they need.
    @Test(
        "A badge's words show whole at its own width, and at accessibility sizes wrap in a narrow space, over its fill",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func badgeTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.label, textSize: textSize) { Badge($0) }
        if textSize.isAccessibilitySize {
            let width = ScriptRenderingTests.labelWidth
            try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: width) { Badge($0) }
        }
    }

    /// A chip's title takes one line at the default sizes, so chips line up; at accessibility sizes it takes as many
    /// lines as it needs.
    @Test(
        "A chip's title shows whole at its own width, and at accessibility sizes wraps in a narrow space, on the chip",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func chipTitle(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let width = textSize.isAccessibilitySize ? ScriptRenderingTests.labelWidth : nil
        let title = textSize.isAccessibilitySize ? sample.title : sample.label
        try ScriptRenderingTests.checkTitle(title, textSize: textSize, width: width) { Chip($0, systemImage: "bell") }
        try ScriptRenderingTests.checkTitle(title, textSize: textSize, width: width) { Chip($0, isSelected: true) }
    }

    @Test(
        "A code's box is as wide as the script's widest digit, which stays inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func codeBoxes(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let digits = (0...9).map { $0.formatted(.number.locale(sample.nativeDigits)) }
        let latin = try ScriptDrawing.draw(CodeCharacterBox(character: "0", alphabet: .digits), textSize: textSize)
        for digit in digits {
            let character = try #require(digit.first)
            let box = CodeCharacterBox(character: character, alphabet: .digits)
            let drawn = try ScriptDrawing.draw(box, textSize: textSize)
            #expect(!drawn.overflows, "\(digit): \(drawn.reach)")
            #expect(drawn.pixels.width == latin.pixels.width, "every box of a code is one width: \(digit)")
        }
    }
}
