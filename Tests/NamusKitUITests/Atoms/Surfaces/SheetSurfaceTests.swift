import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A filter sheet and a safety menu's report form were drawn on the system's own sheet background, in no theme's look,
/// while a footnote's sheet drew the theme's surface by hand: every kit sheet now takes it through one modifier.
@MainActor
struct SheetSurfaceTests {
    /// How opaque the middle of a kit sheet's background is, drawn in `theme`, light, 40 points square.
    static func middleAlpha(in theme: Theme) throws -> UInt8 {
        let drawn = SheetSurfaceBackground()
            .frame(width: 40, height: 40)
            .theme(theme)
            .environment(\.colorScheme, .light)
        let image = try #require(OffscreenDrawing.image(of: drawn, scale: 1))
        let pixels = try #require(Pixels(image))
        return pixels.colour(column: 20, row: 20).alpha
    }

    @Test("A kit sheet is drawn on the theme's sheet surface, and on no other role's")
    func sheetRole() throws {
        var theme = Theme.solid
        for role in SurfaceRole.allCases {
            theme.surfaces[role] = role == .sheet ? .solid(elevation: 0) : .clear
        }
        #expect(try Self.middleAlpha(in: theme) == 255, "the sheet's opaque surface")
        theme.surfaces[.sheet] = .clear
        for role in SurfaceRole.allCases where role != .sheet {
            theme.surfaces[role] = .solid(elevation: 0)
        }
        #expect(try Self.middleAlpha(in: theme) == 0, "never another role's")
    }
}
