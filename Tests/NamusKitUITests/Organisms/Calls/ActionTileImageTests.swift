import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An action tile with the app's picture as its face, such as a service's logo, loaded through the app's image loader:
/// the picture in the symbol's shape once it's there, the symbol until then and wherever it fails.
@MainActor
struct ActionTileImageTests {
    static let logo = ImageReference(id: "pay-logo", accessibilityLabel: Text(verbatim: "Pay logo"))

    @Test("The picture shows once it's loaded; loading, failed, hidden or without a loader, the symbol stays")
    func showsOnceLoaded() {
        #expect(ActionTileLook.showsImage(.loaded))
        #expect(!ActionTileLook.showsImage(.loading))
        #expect(!ActionTileLook.showsImage(.failed))
        #expect(!ActionTileLook.showsImage(.concealed))
        #expect(!ActionTileLook.showsImage(.empty))
    }

    @Test(
        "Until its picture loads, a tile with a picture draws as one with its symbol does, in every theme and style",
        arguments: Theme.Family.allCases, ActionTile.Style.allCases
    )
    func symbolUntilLoaded(family: Theme.Family, style: ActionTile.Style) throws {
        let symbol = ActionTile(Text(verbatim: "Pay"), systemImage: "creditcard", style: style) {}
        let picture = ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: "creditcard", style: style) {}
        let drawnSymbol = try ComponentDirection.draw(symbol, in: family, direction: .leftToRight)
        let drawnPicture = try ComponentDirection.draw(picture, in: family, direction: .leftToRight)
        #expect(drawnPicture.width == drawnSymbol.width && drawnPicture.height == drawnSymbol.height)
        #expect(drawnPicture.ink == drawnSymbol.ink, "\(family), \(style)")
    }

    @Test("VoiceOver reads it as the symbol's tile, by its word and count; the picture says nothing the word doesn't")
    func reading() {
        let tile = ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: "creditcard", badgeCount: 2) {}
        let applied = AppliedAccessibilityReading.values(in: tile.environment(\.imageLoader, FakeImageLoader(.image)))
        let expected = ActionTileLook.accessibility(isToggle: false, isOn: false, badgeCount: 2, progress: nil)
        #expect(applied.contains(expected))
        #expect(applied.contains(.hidden), "the picture is decoration")
    }

    @Test("Each form takes its word as a key, a resource, a string or a Text, and a tap writes tapped, never the word")
    func formsAndLog() throws {
        let resource = LocalizedStringResource(stringLiteral: "Pay")
        let tiles = [
            ActionTile(resource, image: Self.logo, systemImage: "creditcard") {},
            ActionTile(String("Pay"), image: Self.logo, systemImage: "creditcard") {},
            ActionTile(Text(verbatim: "Pay"), image: nil, systemImage: "creditcard") {}
        ]
        #expect(tiles.count == 3)
        let log = ComponentLog()
        var paid = 0
        try DrawnAccessibility(
            ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: "creditcard") { paid += 1 }.log(log.log)
        ).activate()
        #expect(paid == 1)
        let tile = log.sink.entries.filter { $0.category == ActionTileEvents.category }
        #expect(tile.map(LogCoverageTests.Written.init) == [LogCoverageTests.Written(.info, "tapped")])
    }

    @Test("The gallery shows a tile with the app's picture")
    func sample() {
        #expect(CallSample.allCases.contains(.actionTileImage))
    }
}
