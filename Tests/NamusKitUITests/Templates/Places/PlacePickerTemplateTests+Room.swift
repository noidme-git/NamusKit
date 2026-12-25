import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How a place picker shares a short screen: the map keeps the room its recentre button needs, and at accessibility
/// text sizes the search scrolls with the places, so neither draws over the map or past the screen.
@MainActor
struct PlacePickerTemplateRoomTests {
    @Test("The panel takes its share of the screen, less where the map would keep less than its button's room")
    func panelLeavesTheButtonRoom() {
        #expect(PlacePickerTemplateLook.panelHeight(in: 640, isSearching: false, share: 0.5, mapKeeps: 100) == 320)
        #expect(PlacePickerTemplateLook.panelHeight(in: 160, isSearching: false, share: 0.75, mapKeeps: 100) == 60)
        #expect(PlacePickerTemplateLook.panelHeight(in: 80, isSearching: false, share: 0.75, mapKeeps: 100) == 0)
        #expect(PlacePickerTemplateLook.panelHeight(in: 160, isSearching: true, share: 0.75, mapKeeps: 100) == 160)
    }

    /// At the largest text size a phone's bar left the map less room than its recentre button, whose top drew past the
    /// screen's.
    @Test("The map keeps its recentre button's room, so the button draws inside the screen however tall the bar")
    func mapKeepsButtonRoom() throws {
        let picker = PlacePickerTemplate {
            Color(ComponentDirection.red)
        } places: { _ in
            Text(verbatim: "Corner Café")
        } bar: { _ in
            // Leaves the map and the panel 160 points: a quarter of it is less than the button's room.
            Color(ComponentDirection.blue).frame(height: 480)
        } recentre: {}
        try ComponentDirection.expectDraws(
            picker.environment(\.dynamicTypeSize, .accessibility3),
            width: 390,
            height: 640,
            family: .solid,
            direction: .leftToRight
        )
    }

    /// The search stood above the places at its own height, so in a panel shorter than it, it drew over the map.
    @Test("At accessibility text sizes the search scrolls with the places, so a short panel never draws over the map")
    func searchScrollsAtLargeText() throws {
        let picker = PlacePickerTemplate {
            Color(ComponentDirection.blue)
        } search: {
            Color(ComponentDirection.red).frame(height: 200)
        } bar: { _ in
            Color.clear.frame(height: 400)
        }
        .frame(width: 390, height: 640)
        .environment(\.dynamicTypeSize, .accessibility1)
        let rows = try #require(try TemplateDrawing.draw(picker).rowSpan(showing: ComponentDirection.blue))
        // The bar leaves 240 points, of which the panel takes three quarters and the map the rest, at a pixel a point.
        #expect(abs(rows.count - 60) <= 2, "the map, whole: \(rows.count) rows")
    }
}
