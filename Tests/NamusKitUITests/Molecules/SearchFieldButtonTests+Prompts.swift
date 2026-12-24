import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The button form whose prompts take turns, such as a home screen's "Search for chairs", then "Search for lamps":
/// the field's own slow cross-fade, still on the first under Reduce Motion and while VoiceOver runs, which hears
/// "Search", a button, with the first prompt as its value.
extension SearchFieldButtonTests {
    @Test("Given prompts, the button opens the search and its prompts take turns; one shows plain, none \"Search\"")
    func promptsInit() {
        let chairs = Text(verbatim: "Search for chairs")
        let lamps = Text(verbatim: "Search for lamps")
        let turning = SearchField(prompts: [chairs, lamps]) {}
        #expect(turning.opensSearch != nil, "a button: it opens the app's search")
        #expect(turning.rotation?.prompts == [chairs, lamps])
        #expect(AppliedAccessibilityReading.values(in: turning)
            .contains(SearchFieldLook.buttonAccessibility(prompt: chairs)), "read by the first prompt")
        #expect(SearchField(prompts: [chairs]) {}.rotation == nil, "one prompt doesn't take turns")
        #expect(AppliedAccessibilityReading.values(in: SearchField(prompts: []) {})
            .contains(SearchFieldLook.buttonAccessibility(prompt: Text(KitWords.search))), "none reads \"Search\"")
    }

    @Test("Drawn at the second prompt's turn, the button shows it and not the first")
    func buttonDrawnTurn() throws {
        let prompts = [ComponentDirection.red, ComponentDirection.blue].map { ComponentDirection.probe($0) }
        // Ten-minute turns, started fifteen minutes ago: the second's turn lasts five minutes past the drawing.
        var button = SearchField(prompts: prompts, interval: .seconds(600)) {}
        button.rotation?.start = Date.now.addingTimeInterval(-900)
        let drawn = try ComponentDirection.draw(button.frame(width: 300), in: .solid, direction: .leftToRight)
        #expect(drawn.centreColumn(of: ComponentDirection.blue) != nil, "the second prompt's turn, half through it")
        #expect(drawn.centreColumn(of: ComponentDirection.red) == nil, "the first waits its turn")
    }

    @Test("Drawn under Reduce Motion, the button shows the first prompt and not the next")
    func buttonDrawnStill() throws {
        let prompts = [ComponentDirection.red, ComponentDirection.blue].map { ComponentDirection.probe($0) }
        var button = SearchField(prompts: prompts, interval: .seconds(600)) {}
        button.rotation?.start = Date.now.addingTimeInterval(-900)
        let still = button.frame(width: 300).environment(\._accessibilityReduceMotion, true)
        let drawn = try ComponentDirection.draw(still, in: .solid, direction: .leftToRight)
        #expect(drawn.centreColumn(of: ComponentDirection.red) != nil, "the first prompt stays")
        #expect(drawn.centreColumn(of: ComponentDirection.blue) == nil, "no turn under Reduce Motion")
    }

    @Test("A button whose prompts take turns draws inside its frame in every theme and both directions",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func buttonDraws(family: Theme.Family, direction: LayoutDirection) throws {
        let button = SearchField(prompts: [Text(verbatim: "Search for chairs"), Text(verbatim: "Lamps")]) {}
        try ComponentDirection.expectDraws(button, width: 300, height: 60, family: family, direction: direction)
    }
}
