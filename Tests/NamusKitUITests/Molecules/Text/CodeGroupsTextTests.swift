import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A code in groups: how it splits, how many groups go on a row, what VoiceOver reads, its order in right-to-left
/// layouts, and a long group at the largest text size.
struct CodeGroupsTextTests {
    /// A code, its group length, and the groups it splits into.
    struct SplitCase: Sendable {
        let code: String
        let groupLength: Int
        let groups: [String]
    }

    @Test("A code splits into groups of the length asked for, dropping spaces and line breaks", arguments: [
        SplitCase(code: "0521713906452", groupLength: 5, groups: ["05217", "13906", "452"]),
        SplitCase(code: "ab12 cd34\nef56", groupLength: 4, groups: ["ab12", "cd34", "ef56"]),
        SplitCase(code: "123", groupLength: 0, groups: ["1", "2", "3"]),
        SplitCase(code: "", groupLength: 5, groups: [])
    ])
    func split(of testCase: SplitCase) {
        #expect(CodeGroups.split(testCase.code, groupLength: testCase.groupLength) == testCase.groups)
    }

    @Test("As many groups go on a row as fit, up to the most asked for, and never more than there are")
    func columns() {
        #expect(CodeGroups.columnChoices(groupCount: 12, maximum: 4) == [4, 3, 2, 1])
        #expect(CodeGroups.columnChoices(groupCount: 12, maximum: 6) == [6, 5, 4, 3, 2, 1])
        #expect(CodeGroups.columnChoices(groupCount: 2, maximum: 4) == [2, 1])
        #expect(CodeGroups.columnChoices(groupCount: 0, maximum: 4) == [1])
        #expect(CodeGroups.columnChoices(groupCount: 5, maximum: 0) == [1])
        #expect(CodeGroups.rows(count: 5, columns: 2) == [[0, 1], [2, 3], [4]])
        #expect(CodeGroups.rows(count: 0, columns: 4).isEmpty)
    }

    @Test("VoiceOver reads one group at a time, spelling out its characters")
    func reading() {
        let accessibility = CodeGroups.accessibility(of: "05217")
        #expect(accessibility == .reading(.characters("05217")))
        #expect(accessibility.englishLabel == "05217")
        #expect(!accessibility.isHidden && accessibility.traits == [])
        #expect(CodeGroups.containerAccessibility == ViewAccessibility(element: .container))
    }

    /// Two people compare a code on phones in different languages: in a right-to-left layout the code must still read
    /// left to right, its first group on the left.
    @Test("The first group stays on the left in both directions",
          arguments: [LayoutDirection.leftToRight, .rightToLeft])
    @MainActor
    func keepsItsOrder(direction: LayoutDirection) throws {
        // A first group of heavy letters and a last of light ones: the heavier ink shows which is where.
        let view = CodeGroupsText("WWWWW.....", groupLength: 5)
            .theme(.solid)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pixels = try #require(Pixels(image))
        let half = pixels.width / 2
        let height = pixels.height
        let left = pixels.ink(inside: PixelFrame(left: 0, top: 0, width: half, height: height))
        let right = pixels.ink(inside: PixelFrame(left: half, top: 0, width: pixels.width - half, height: height))
        #expect(left > 2 * right, "the first group isn't on the left: \(left) against \(right)")
    }

    /// Each group kept its whole width, so a long group at the largest text size ran past the screen's edge. The
    /// group here is wider than its space at every text size, as the Mac draws text at one size whatever it's asked.
    @Test("A group wider than the space wraps inside it, as a long one does at the largest text size")
    @MainActor
    func longGroupWraps() throws {
        let frame = PixelFrame(left: 40, top: 0, width: 120, height: 0)
        let group = "ABCDEFGHJKLMNPQRSTUVWXYZ234567"
        let view = CodeGroupsText(group, groupLength: group.count)
            .frame(width: CGFloat(frame.width))
            .padding(.horizontal, CGFloat(frame.left))
            .theme(.solid)
            .environment(\.dynamicTypeSize, .accessibility5)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pointWidth = frame.width + 2 * frame.left
        try #require(image.width % pointWidth == 0, "drawn at a fractional scale: \(image.width) pixels")
        let scale = image.width / pointWidth
        let pixels = try #require(Pixels(image))
        let inside = PixelFrame(left: frame.left * scale, top: 0, width: frame.width * scale, height: pixels.height)
        #expect(pixels.isVisible(inside: inside))
        #expect(!pixels.isVisible(outside: inside), "the group ran past its space")
    }
}
