import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An album's tiles in the frame they're given: where each goes, and that the first starts at the leading edge.
@MainActor
struct AlbumLayoutTests {
    @Test("One fills the frame, two sit side by side, three one over two, four two by two, the spacing between")
    func frames() {
        let size = CGSize(width: 102, height: 102)
        let half: CGFloat = 50
        #expect(AlbumLayout.frames(count: 0, in: size, spacing: 2).isEmpty)
        #expect(AlbumLayout.frames(count: 1, in: size, spacing: 2) == [CGRect(origin: .zero, size: size)])
        #expect(AlbumLayout.frames(count: 2, in: size, spacing: 2) == [
            CGRect(x: 0, y: 0, width: half, height: 102),
            CGRect(x: 52, y: 0, width: half, height: 102)
        ])
        #expect(AlbumLayout.frames(count: 3, in: size, spacing: 2) == [
            CGRect(x: 0, y: 0, width: 102, height: half),
            CGRect(x: 0, y: 52, width: half, height: half),
            CGRect(x: 52, y: 52, width: half, height: half)
        ])
        #expect(AlbumLayout.frames(count: 4, in: size, spacing: 2) == [
            CGRect(x: 0, y: 0, width: half, height: half),
            CGRect(x: 52, y: 0, width: half, height: half),
            CGRect(x: 0, y: 52, width: half, height: half),
            CGRect(x: 52, y: 52, width: half, height: half)
        ])
    }

    @Test("Past the fourth, a tile gets no room; spacing wider than the frame leaves tiles none, never less")
    func noRoom() {
        let six = AlbumLayout.frames(count: 6, in: CGSize(width: 102, height: 102), spacing: 2)
        #expect(six.count == 6)
        #expect(six.dropFirst(4).allSatisfy { $0.size == .zero })
        let squeezed = AlbumLayout.frames(count: 2, in: CGSize(width: 1, height: 1), spacing: 4)
        #expect(squeezed.allSatisfy { $0.width == 0 })
    }

    @Test("The first tile starts at the leading edge, in either direction", arguments: ComponentDirection.directions)
    func leadingFirst(direction: LayoutDirection) throws {
        let album = AlbumLayout(spacing: 2) {
            Color(ComponentDirection.red)
            Color(ComponentDirection.blue)
        }
        .frame(width: 100, height: 50)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: album,
            family: .solid,
            direction: direction
        )
    }
}
