import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Component tokens reach what's drawn: a chip and an icon button drawn under `componentTokens(_:_:)` take its
/// values, through the environment and the components' own chrome, nearest layer last.
@MainActor
struct ComponentTokensDrawingTests {
    /// The size `view` is drawn at, in whole points.
    static func size(of view: some View) throws -> CGSize {
        let image = try #require(OffscreenDrawing.image(of: view.theme(.solid), scale: 1))
        return CGSize(width: image.width, height: image.height)
    }

    @Test("A chip drawn under a part of the app's padding is as much wider as the padding says")
    func chipPadding() throws {
        let standard = try Self.size(of: Chip(String("Aa")))
        let padded = try Self.size(of: Chip(String("Aa")).componentTokens(
            \.chip,
            ChipTokens(padding: Theme.ControlPadding(vertical: 6, horizontal: 32))
        ))
        // The solid theme's small controls are padded 12 points before and after the title.
        #expect(padded.width - standard.width == 40)
        #expect(padded.height == standard.height)
    }

    @Test("An icon button drawn under a part of the app's width takes it, and a nearer part of the app wins")
    func iconButtonDiameter() throws {
        func button() -> some View {
            IconButton(String("Add"), systemImage: "plus", style: .secondary) {}
        }
        let standard = try Self.size(of: button())
        #expect(standard == CGSize(width: 36, height: 36))
        let wider = button().componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 60]))
        #expect(try Self.size(of: wider) == CGSize(width: 60, height: 60))
        // The modifier nearer the button wins over the one around it; a size it doesn't set keeps the outer one's.
        let nested = button()
            .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 52]))
            .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 60, .small: 40]))
        #expect(try Self.size(of: nested) == CGSize(width: 52, height: 52))
        let small = button()
            .controlSize(.small)
            .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 52]))
            .componentTokens(\.iconButton, IconButtonTokens(diameters: [.small: 40]))
        #expect(try Self.size(of: small) == CGSize(width: 40, height: 40))
    }
}
