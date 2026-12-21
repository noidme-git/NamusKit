import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

struct FlowStackTests {
    private static let chip = CGSize(width: 40, height: 20)

    private static func arrange(
        _ sizes: [CGSize],
        width: CGFloat?,
        alignment: FlowAlignment = .leading
    ) -> FlowArrangement {
        FlowArrangement(sizes: sizes, width: width, spacing: 10, lineSpacing: 6, alignment: alignment)
    }

    @Test("Views wrap onto a new line where the next would pass the width, in order")
    func wraps() {
        let arrangement = Self.arrange(Array(repeating: Self.chip, count: 4), width: 100)
        #expect(arrangement.frames == [
            CGRect(x: 0, y: 0, width: 40, height: 20),
            CGRect(x: 50, y: 0, width: 40, height: 20),
            CGRect(x: 0, y: 26, width: 40, height: 20),
            CGRect(x: 50, y: 26, width: 40, height: 20)
        ])
        #expect(arrangement.size == CGSize(width: 90, height: 46))
    }

    @Test("A view that fits exactly stays on the line")
    func exactFit() {
        let arrangement = Self.arrange([Self.chip, Self.chip], width: 90)
        #expect(arrangement.frames.map(\.minY) == [0, 0])
    }

    @Test("Without a finite width, every view stays on one line", arguments: [nil, CGFloat.infinity])
    func oneLine(width: CGFloat?) {
        let arrangement = Self.arrange(Array(repeating: Self.chip, count: 5), width: width)
        #expect(Set(arrangement.frames.map(\.minY)) == [0])
        #expect(arrangement.size == CGSize(width: 5 * 40 + 4 * 10, height: 20))
    }

    @Test("Each line sits at the leading edge, the centre or the trailing edge of the width", arguments: [
        (FlowAlignment.leading, CGFloat(0)), (.center, 5), (.trailing, 10)
    ])
    func alignment(alignment: FlowAlignment, offset: CGFloat) {
        let arrangement = Self.arrange([Self.chip, Self.chip], width: 100, alignment: alignment)
        #expect(arrangement.frames.map(\.minX) == [offset, offset + 50])
    }

    @Test("A view wider than the row takes a line of its own")
    func oversized() {
        let wide = CGSize(width: 150, height: 30)
        let arrangement = Self.arrange([Self.chip, wide, Self.chip], width: 100, alignment: .center)
        #expect(arrangement.frames.map(\.minY) == [0, 26, 62])
        #expect(arrangement.frames[1].minX == 0)
        #expect(arrangement.size.width == 150)
    }

    @Test("A line is as tall as its tallest view, and the others are centred in it")
    func centredInLine() {
        let arrangement = Self.arrange([Self.chip, CGSize(width: 40, height: 40)], width: 200)
        #expect(arrangement.frames.map(\.minY) == [10, 0])
        #expect(arrangement.size.height == 40)
    }

    @Test("Given a minimum spacing, views stay on one line as far apart as the width lets them before they wrap")
    func closerBeforeWrapping() {
        let tile = CGSize(width: 52, height: 70)
        func arrange(_ count: Int) -> FlowArrangement {
            FlowArrangement(
                sizes: Array(repeating: tile, count: count),
                width: 358,
                spacing: 16,
                minimumSpacing: 4,
                lineSpacing: 16,
                alignment: .center
            )
        }
        // Six are 392 points wide 16 apart, too wide for 358, so they sit 9.2 apart, filling the line.
        let six = arrange(6)
        #expect(Set(six.frames.map(\.minY)) == [0])
        #expect(six.frames.first?.minX == 0)
        #expect(abs((six.frames.last?.maxX ?? 0) - 358) < 0.001)
        #expect(six.size.height == 70)
        // Four fit 16 apart, so they keep it, centred.
        #expect(arrange(4).frames.map(\.minX) == [51, 119, 187, 255])
        // Seven don't fit even 4 apart, so they wrap 16 apart: five, then two.
        #expect(arrange(7).frames.map(\.minY) == [0, 0, 0, 0, 0, 86, 86])
        #expect(arrange(7).frames[1].minX - arrange(7).frames[0].maxX == 16)
    }

    @Test("No views take no room")
    func empty() {
        let arrangement = Self.arrange([], width: 100)
        #expect(arrangement.frames.isEmpty)
        #expect(arrangement.size == .zero)
    }

    @Test("SwiftUI's alignments map to a flow's: centre and trailing, and leading for any other")
    func alignmentMapping() {
        #expect(FlowAlignment(.leading) == .leading)
        #expect(FlowAlignment(.center) == .center)
        #expect(FlowAlignment(.trailing) == .trailing)
        #expect(FlowAlignment(.listRowSeparatorLeading) == .leading)
    }
}
