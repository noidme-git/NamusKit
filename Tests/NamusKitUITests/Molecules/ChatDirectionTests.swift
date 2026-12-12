import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The directional conversation molecules, right to left as well as left to right, in every built-in theme: what leads
/// is drawn at the leading edge, the left, or the right right to left.
@MainActor
struct ChatDirectionTests {
    /// A fixed moment, so the time draws the same each time.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    @Test(
        "Someone typing shows at the leading edge of the timeline: the left, or the right right to left",
        arguments: Theme.Family.allCases
    )
    func typingLeads(family: Theme.Family) throws {
        let indicator = TypingIndicator(Text(verbatim: "Ada is typing"))
            .frame(width: 300)
        for direction in ComponentDirection.directions {
            let pixels = try ComponentDirection.draw(indicator, in: family, direction: direction)
            let bubble = try ComponentDirection.inkCentre(of: pixels)
            let middle = Double(pixels.width) / 2
            if direction == .leftToRight {
                #expect(bubble < middle, "\(family), \(direction): bubble at \(bubble), middle at \(middle)")
            } else {
                #expect(bubble > middle, "\(family), \(direction): bubble at \(bubble), middle at \(middle)")
            }
        }
    }

    @Test(
        "A time line's delivery mark comes last, at the trailing edge, after the flags and the time",
        arguments: Theme.Family.allCases
    )
    func deliveryMarkTrails(family: Theme.Family) throws {
        // Read, so the mark alone is in the accent; the flags and the time are in quieter colours.
        let line = TimestampLine(Self.moment, status: .read, flags: [.edited, .starred])
        let accent = family.theme.palette(for: .light).accent.text
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(accent, isLeading: false, in: line, family: family, direction: direction)
        }
    }

    @Test(
        "A voice message's played part fills from the leading edge: the left, or the right right to left",
        arguments: Theme.Family.allCases
    )
    func playedPartLeads(family: Theme.Family) throws {
        // Failed, so its button is in danger's colour, and played, so its microphone is quiet: the played bars alone
        // are in the accent.
        let player = VoiceClipPlayer(
            levels: Array(repeating: 0.8, count: 40),
            duration: .seconds(40),
            state: .failed,
            position: .constant(.seconds(12)),
            rate: .constant(1),
            isPlayed: true,
            onPlay: {},
            onPause: {}
        )
        .frame(width: 280)
        let accent = family.theme.palette(for: .light).accent.text
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(accent, isLeading: true, in: player, family: family, direction: direction)
        }
    }
}
