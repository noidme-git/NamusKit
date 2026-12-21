import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The place picker with a pin at the centre of the app's map: where the pin is drawn, that VoiceOver skips it, and
/// what the map settling under it writes and does.
extension PlacePickerTemplateTests {
    /// A picker whose map is red and has the pin over it, keeping its proxy in `kept` and counting the app's answers in
    /// `moves`.
    static func pinnedPicker(
        kept: KeptPlacePickerProxy = KeptPlacePickerProxy(),
        moves: HeldValue<Int> = HeldValue(0),
        isSearching: Bool = false
    ) -> some View {
        PlacePickerTemplate(isSearching: isSearching) { picker in
            Color(ComponentDirection.red)
                .onAppear { kept.keep(picker) }
        } places: { _ in
            Text(verbatim: "Corner Café")
        } pinMoved: {
            moves.value += 1
        }
        .frame(width: 390, height: 640)
    }

    /// Where the map, drawn red, lies, and the rows and columns of it that something else covers along its middle
    /// column and its middle row: the pin, where there's one.
    struct PinSpans {
        /// The map's rows.
        let mapRows: ClosedRange<Int>
        /// The map's columns, inside the screen's margins.
        let mapColumns: ClosedRange<Int>
        /// The rows of the map's middle column something covers.
        let rows: [Int]
        /// The columns of the map's middle row something covers.
        let columns: [Int]
    }

    /// The spans of `view`, drawn in `direction`.
    static func pinSpans(in view: some View, direction: LayoutDirection) throws -> PinSpans {
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: direction)
        let mapRows = pixels.rows(showing: ComponentDirection.red)
        let top = try #require(mapRows.first)
        let bottom = try #require(mapRows.last)
        // A row well above the middle, clear of the pin and of any rounded corner, gives the map's edges.
        let clearRow = top + (bottom - top) / 4
        let mapColumns = (0..<pixels.width).filter { pixels.shows(ComponentDirection.red, column: $0, row: clearRow) }
        let left = try #require(mapColumns.first)
        let right = try #require(mapColumns.last)
        let middleColumn = (left + right) / 2
        let middleRow = (top + bottom) / 2
        return PinSpans(
            mapRows: top...bottom,
            mapColumns: left...right,
            rows: (top...bottom).filter { !pixels.shows(ComponentDirection.red, column: middleColumn, row: $0) },
            columns: (left...right).filter { !pixels.shows(ComponentDirection.red, column: $0, row: middleRow) }
        )
    }

    @Test("The pin sits at the centre of the app's map, in both directions", arguments: ComponentDirection.directions)
    func pinAtCentre(direction: LayoutDirection) throws {
        let spans = try Self.pinSpans(in: Self.pinnedPicker(), direction: direction)
        let rows = try #require(spans.rows.first)...(try #require(spans.rows.last))
        let columns = try #require(spans.columns.first)...(try #require(spans.columns.last))
        let map = (rows: spans.mapRows, columns: spans.mapColumns)
        // The pin's middle within two pixels of the map's, across and down.
        #expect(
            abs((rows.lowerBound + rows.upperBound) - (map.rows.lowerBound + map.rows.upperBound)) <= 4,
            "rows \(rows) in \(map.rows)"
        )
        #expect(
            abs((columns.lowerBound + columns.upperBound) - (map.columns.lowerBound + map.columns.upperBound)) <= 4,
            "columns \(columns) in \(map.columns)"
        )
        // A mark, not a band: far narrower than the map.
        #expect(columns.count < map.columns.count / 4)
    }

    @Test("Without the pin form, nothing covers the map's middle")
    func noPinWithoutPinForm() throws {
        let picker = PlacePickerTemplate {
            Color(ComponentDirection.red)
        } places: { _ in
            Text(verbatim: "Corner Café")
        }
        .frame(width: 390, height: 640)
        let spans = try Self.pinSpans(in: picker, direction: .leftToRight)
        #expect(spans.rows.isEmpty)
        #expect(spans.columns.isEmpty)
    }

    @Test("VoiceOver skips the pin: the app's address line says where it stands")
    func pinIsHidden() {
        #expect(PlacePickerTemplateLook.pinAccessibility.isHidden)
        let applied = AppliedAccessibilityReading.values(in: Self.pinnedPicker())
        #expect(applied.contains(PlacePickerTemplateLook.pinAccessibility))
    }

    @Test("The map settling under the pin is written at info, with no place, before the app's answer runs")
    func pinMoved() throws {
        let log = ComponentLog()
        let kept = KeptPlacePickerProxy()
        let moves = HeldValue(0)
        _ = Stage(Self.pinnedPicker(kept: kept, moves: moves).log(log.log))
        let picker = try #require(kept.proxy)
        picker.movePin()
        picker.movePin()
        #expect(moves.value == 2)
        let written = log.sink.entries.filter { $0.category == PlacePickerTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "pinMoved"),
            Written(.info, "pinMoved")
        ])
    }

    @Test("While people search, the pin folds away with the map, and VoiceOver skips both")
    func pinFoldsWithMap() {
        let applied = AppliedAccessibilityReading.values(in: Self.pinnedPicker(isSearching: true))
        #expect(applied.contains(PlacePickerTemplateLook.map(isShown: false)))
    }

    @Test("At the largest text size the pin still sits in the map's middle", arguments: [
        DynamicTypeSize.accessibility5
    ])
    func pinAtLargestText(size: DynamicTypeSize) throws {
        let spans = try Self.pinSpans(
            in: Self.pinnedPicker().environment(\.dynamicTypeSize, size),
            direction: .leftToRight
        )
        #expect(!spans.rows.isEmpty)
        #expect(!spans.columns.isEmpty)
    }
}
