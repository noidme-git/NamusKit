import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct EmptyStateTests {
    /// The symbol was in the secondary text colour. It's an ``Icon`` in the palette's colour for marks now, as the
    /// kit's other marks are: the empty state's default look, which its documentation records.
    @Test("The symbol is drawn in the palette's colour for marks, not the secondary text colour")
    func symbolColour() throws {
        let palette = Theme.solid.palette(for: .light)
        try #require(!palette.icon.isClose(to: palette.secondaryText))
        let view = EmptyState(String("Nothing here"), systemImage: "tray.fill")
            .frame(width: 320, height: 320)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pixels = try #require(Pixels(image))
        #expect(pixels.count(of: palette.icon, inColumns: 0..<pixels.width) > 0)
        #expect(pixels.count(of: palette.secondaryText, inColumns: 0..<pixels.width) == 0)
    }

    /// It told its actions by their type, so actions the app filled with an `if` that's false were logged as there.
    @Test("Actions the app fills with nothing, as an `if` that's false, are written as none, as no actions are")
    func unfilledActions() {
        let showsRetry = false
        let log = ComponentLog()
        _ = Stage(
            EmptyState(String("No orders yet"), systemImage: "bag") {
                if showsRetry {
                    Button(String("Shop now")) {}
                }
            }
            .log(log.log)
        )
        _ = Stage(
            EmptyState(String("No orders yet"), systemImage: "bag") { Button(String("Shop now")) {} }.log(log.log)
        )
        #expect(log.sink.entries.filter { $0.category == EmptyStateEvents.category }.map(\.message) == [
            "appeared kind=empty description=false actions=false",
            "disappeared",
            "appeared kind=empty description=false actions=true",
            "disappeared"
        ])
    }
}
