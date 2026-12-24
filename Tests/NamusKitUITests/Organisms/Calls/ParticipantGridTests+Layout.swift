import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where a call's grid puts its tiles for the space it's given: its columns, how many tiles it makes room for, and
/// each tile's frame.
extension ParticipantGridTests {
    @Test("On a phone held upright two tiles stack, three or four go two to a row; a wide space sets them side by side")
    func columns() {
        let phone = CGSize(width: 360, height: 640)
        #expect((1...4).map { ParticipantGridLook.columns(tiles: $0, in: phone, spacing: 4) } == [1, 1, 2, 2])
        let wide = CGSize(width: 844, height: 390)
        #expect(ParticipantGridLook.columns(tiles: 2, in: wide, spacing: 4) == 2)
        #expect(ParticipantGridLook.columns(tiles: 3, in: wide, spacing: 4) == 3)
    }

    @Test("A phone makes room for four tiles either way up; a tablet for as many as keep the tokens' smallest side")
    func capacity() {
        let side = ParticipantGridTokens.standardMinimumTileSide
        let phones = [CGSize(width: 360, height: 640), CGSize(width: 440, height: 860), CGSize(width: 956, height: 440)]
        for phone in phones {
            #expect(ParticipantGridLook.capacity(in: phone, spacing: 4, minimumSide: side) == 4, "\(phone)")
        }
        #expect(ParticipantGridLook.capacity(in: .zero, spacing: 4, minimumSide: side) == 4, "before it's measured")
        let tablet = CGSize(width: 820, height: 1180)
        let capacity = ParticipantGridLook.capacity(in: tablet, spacing: 4, minimumSide: side)
        #expect(capacity == 12)
        let columns = ParticipantGridLook.columns(tiles: capacity, in: tablet, spacing: 4)
        let frames = ParticipantGridLook.gridFrames(count: capacity, columns: columns, in: tablet, spacing: 4)
        #expect(frames.allSatisfy { min($0.width, $0.height) >= side })
        #expect(ParticipantGridLook.stripCapacity(width: 360, stripHeight: 120, spacing: 4) == 4)
        #expect(ParticipantGridLook.stripCapacity(width: 820, stripHeight: 120, spacing: 4) == 8)
    }

    @Test("Drawn in a tablet's space, the grid shows everyone: it makes room for the tiles its own space holds")
    func tabletShowsEveryone() {
        let applied = AppliedAccessibilityReading.values(in: Self.grid(5).frame(width: 820, height: 1180))
        let tile = ParticipantGridLook.tileAccessibility(isFocused: false)
        #expect(applied.filter { $0 == tile }.count == 6, "five people and you")
        #expect(!applied.contains(ParticipantGridLook.overflowAccessibility(3)), "no count of people left out")
    }

    @Test("A short last row's last tile spans the columns it leaves; focused, the rest share a row under the large one")
    func frames() {
        let size = CGSize(width: 360, height: 640)
        func frames(_ count: Int, _ arrangement: ParticipantArrangement) -> [CGRect] {
            ParticipantGridLook.frames(count: count, arrangement: arrangement, in: size, spacing: 4, stripHeight: 120)
        }
        #expect(frames(3, .grid) == [
            CGRect(x: 0, y: 0, width: 178, height: 318),
            CGRect(x: 182, y: 0, width: 178, height: 318),
            CGRect(x: 0, y: 322, width: 360, height: 318)
        ])
        #expect(frames(3, .focused) == [
            CGRect(x: 0, y: 0, width: 360, height: 516),
            CGRect(x: 0, y: 520, width: 178, height: 120),
            CGRect(x: 182, y: 520, width: 178, height: 120)
        ])
        let whole = CGRect(origin: .zero, size: size)
        #expect(frames(2, .oneToOne) == [whole, whole], "your tile floats in a corner of all of it")
    }
}
