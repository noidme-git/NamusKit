import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Who voted for an option: where their faces sit, so every bar keeps one scale, and what the cut-outs between the
/// faces are drawn in.
extension PollCardTests {
    /// Two options with two votes each, neither the person's: bars of one length on one scale.
    static let even = [
        PollOption(id: "station", title: Text(verbatim: "The station"), voteCount: 2),
        PollOption(id: "cafe", title: Text(verbatim: "The café"), voteCount: 2)
    ]

    /// Two faces drawn as photos in colours no theme uses, so nothing of a face reads as the card's own colours.
    static func probeFaces() throws -> [Avatar] {
        [
            Avatar("Asha Rao", image: try ComponentDirection.probeImage(ComponentDirection.red), size: .small),
            Avatar("Ravi Kumar", image: try ComponentDirection.probeImage(ComponentDirection.blue), size: .small)
        ]
    }

    /// The length, in pixels, of each bar's filled part, top first: the fill's run in the middle row of each band of
    /// rows the fill shows in.
    static func filledLengths(in drawn: ScriptDrawing.Drawn) -> [Int] {
        let fill = TrackLook.fill(tone: .accent, isEnabled: true, in: Theme.solid.palette(for: .light))
        var bands: [[Int]] = []
        for row in drawn.pixels.rows(showing: fill) {
            if let last = bands.last?.last, last == row - 1 {
                bands[bands.count - 1].append(row)
            } else {
                bands.append([row])
            }
        }
        return bands.map { band in drawn.pixels.columns(in: band[band.count / 2], drawnIn: fill).count }
    }

    /// The faces beside the station's row took its width, so its bar, at half the votes as the café's, drew shorter.
    @Test(
        "Every option's bar is on one scale: as long as another with as many votes, whoever voted shows under it",
        arguments: [DynamicTypeSize.large, .accessibility3]
    )
    func barsOnOneScale(textSize: DynamicTypeSize) throws {
        let card = PollCard(Self.question, options: Self.even, total: 4, voters: ["station": try Self.probeFaces()],
                            onVote: Self.vote)
        let lengths = Self.filledLengths(in: try ScriptDrawing.draw(card, textSize: textSize, width: 320))
        try #require(lengths.count == 2, "one bar for each option: \(lengths)")
        #expect(abs(lengths[0] - lengths[1]) <= ScriptDrawing.scale, "\(lengths)")
        let faceless = PollCard(Self.question, options: Self.even, total: 4, onVote: Self.vote)
        let alone = Self.filledLengths(in: try ScriptDrawing.draw(faceless, textSize: textSize, width: 320))
        #expect(alone == lengths, "the faces change no bar's length")
    }

    /// How many pixels show the screen's background colour, solid and light, in `drawn`.
    static func backgroundPixels(in drawn: ScriptDrawing.Drawn) -> Int {
        let background = Theme.solid.palette(for: .light).background
        return drawn.pixels.count(of: background, inColumns: 0..<drawn.pixels.width)
    }

    /// The person's own poll, with who voted, in their outgoing bubble, on which the card sits.
    static func pollInBubble(voters: [Avatar]) -> some View {
        Bubble(side: .trailing, date: BubbleTests.moment, status: .read) {
            PollCard(Self.question, options: Self.even, total: 4, voters: ["station": voters], on: .outgoingBubble,
                     onVote: Self.vote)
        }
    }

    /// In a bubble, the cut-out round each face was the screen's background, a ring of another colour on the bubble.
    @Test("In a bubble, the cut-outs between the faces of who voted are the bubble's colour, not the screen's")
    func cutOutsOnTheBubble() throws {
        let palette = Theme.solid.palette(for: .light)
        let bubble = SurfaceLook(SurfaceRequest(role: .outgoingBubble), in: Theme.solid, appearance: .light)
        let screen = SurfaceLook(SurfaceRequest(role: .background), in: Theme.solid, appearance: .light)
        try #require(bubble.fill != screen.fill, "the bubble and the screen differ in colour")
        try #require(screen.fill == .color(palette.background), "the screen is the palette's background")
        let withFaces = try ScriptDrawing.draw(Self.pollInBubble(voters: try Self.probeFaces()), textSize: .large,
                                               width: 340)
        let withoutFaces = try ScriptDrawing.draw(Self.pollInBubble(voters: []), textSize: .large, width: 340)
        let rings = Self.backgroundPixels(in: withFaces) - Self.backgroundPixels(in: withoutFaces)
        #expect(rings <= ScriptDrawing.noticeableDifference, "\(rings) more pixels in the screen's colour")
    }
}
