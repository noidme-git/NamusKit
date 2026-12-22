import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A template's chrome that follows the scroll, which a screen opts into by marking its parts: the top bar's parts
/// that fold away while people scroll down and come back as they scroll up, and a bottom bar held back until a marker
/// has scrolled away. Nothing moves under Reduce Motion or with VoiceOver; what it writes, at debug.
@MainActor
struct TemplateChromeTests {
    /// How far people scroll one way before the folding parts follow, in points.
    static let travel: CGFloat = 24

    /// A fold of parts too short to wait on, that has followed `offsets` in turn, through content that scrolls
    /// `extent` points.
    private static func fold(after offsets: [CGFloat], extent: CGFloat = 2_000) -> TemplateChromeFold {
        var fold = TemplateChromeFold()
        for offset in offsets {
            fold.follow(TemplateScroll(offset: offset, extent: extent), travel: travel, foldingHeight: 0)
        }
        return fold
    }

    @Test("At the top, the folding parts show")
    func showsAtTheTop() {
        #expect(!Self.fold(after: [0]).isFolded)
        #expect(!Self.fold(after: [0, 200, 0]).isFolded)
    }

    @Test("Scrolling down folds the parts once people have gone the travel, not before")
    func foldsGoingDown() {
        #expect(!Self.fold(after: [0, 10, 20]).isFolded)
        #expect(Self.fold(after: [0, 10, 20, 30]).isFolded)
    }

    @Test("Scrolling up brings them back once people have come the travel back from where they turned, not before")
    func showsGoingUp() {
        #expect(Self.fold(after: [0, 300, 290]).isFolded)
        #expect(!Self.fold(after: [0, 300, 270]).isFolded)
        #expect(Self.fold(after: [0, 300, 270, 500]).isFolded, "folds again going down the travel from 270")
    }

    @Test("A bounce past the end, or back from it, changes nothing")
    func bounceChangesNothing() {
        #expect(Self.fold(after: [0, 300, 2_000, 2_060, 2_000], extent: 2_000).isFolded)
        #expect(!Self.fold(after: [0, 300, 200, 2_060, 2_010], extent: 2_000).isFolded)
    }

    @Test("Content that doesn't scroll, shorter than the screen, never folds")
    func shortContentNeverFolds() {
        #expect(!Self.fold(after: [0, 40, 80], extent: 0).isFolded)
    }

    @Test("A scroll view's geometry reads as how far it is from its top and can go, past its insets, and its room")
    func scrollReading() {
        let geometry = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 40),
            contentSize: CGSize(width: 390, height: 2_000),
            contentInsets: EdgeInsets(top: 100, leading: 0, bottom: 60, trailing: 0),
            containerSize: CGSize(width: 390, height: 844)
        )
        let room = TemplateScroll.Room(height: 844, top: 100, bottom: 60)
        #expect(TemplateScroll(geometry) == TemplateScroll(offset: 140, extent: 1_316, position: 40, room: room))
    }

    @Test(
        "The chrome moves only where motion moves and VoiceOver is off",
        arguments: [
            (Theme.MotionStyle.standard, false, true),
            (.calm, false, true),
            (.expressive, false, true),
            (.reduced, false, false),
            (.standard, true, false)
        ]
    )
    func movesOnlyWhereItMay(motion: Theme.MotionStyle, isVoiceOverRunning: Bool, moves: Bool) {
        #expect(TemplateChromeLook.moves(motion: motion, isVoiceOverRunning: isVoiceOverRunning) == moves)
    }

    @Test("A held bar shows once its marker has scrolled away, and always where the chrome doesn't move")
    func heldBar() {
        #expect(TemplateChromeLook.showsBar(isHeld: false, chromeMoves: true))
        #expect(!TemplateChromeLook.showsBar(isHeld: true, chromeMoves: true))
        #expect(TemplateChromeLook.showsBar(isHeld: true, chromeMoves: false))
    }

    @Test("A part marked to fold is read so by the screen; the parts left unmarked stay pinned")
    func marksFoldingParts() {
        let probe = FoldingProbe()
        _ = ImageRenderer(
            content: Group(subviews: Group {
                Text(verbatim: "Search")
                Text(verbatim: "Deliver to Pune").foldsOnScroll()
            }) { parts in
                probe.record(parts.map(\.containerValues.foldsOnScroll))
            }
        ).cgImage
        #expect(probe.folds == [false, true])
    }

    @Test("The chrome's events write the fold and the bar at debug, never the app's words")
    func entries() {
        let log = ComponentLog()
        let events = GridTemplateEvents(log: log.log)
        events.chrome(isFolded: true)
        events.chrome(isFolded: false)
        events.barShown()
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "chrome state=folded"),
            LogCoverageTests.Written(.debug, "chrome state=shown"),
            LogCoverageTests.Written(.debug, "barShown")
        ])
    }
}

/// What a probe read of the parts it was given: whether each folds.
@MainActor
private final class FoldingProbe {
    var folds: [Bool] = []

    /// Records `folds` and draws a line, so the parts are read as it's drawn.
    func record(_ folds: [Bool]) -> some View {
        self.folds = folds
        return Text(verbatim: "Parts")
    }
}
