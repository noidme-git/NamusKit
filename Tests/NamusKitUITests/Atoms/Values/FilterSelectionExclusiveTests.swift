import SwiftUI
import Testing
@testable import NamusKitUI

/// The options that stand alone, such as "Doesn't matter", in a ``FilterSelection``.
struct FilterSelectionExclusiveTests {
    /// A language facet that takes any number of options, led by one that stands alone.
    private let language = FilterFacet(id: "language", title: Text("Mother tongue"), kind: .options([
        .init(id: "any", title: Text("Doesn't matter"), isExclusive: true),
        .init(id: "hindi", title: Text("Hindi")),
        .init(id: "tamil", title: Text("Tamil")),
        .init(id: "open", title: Text("Open to all"), isExclusive: true)
    ], allowsMultiple: true, isSearchable: true))

    /// A colour facet that takes any number of options, none of which stands alone.
    private let colour = FilterFacet(id: "colour", title: Text("Colour"), kind: .options([
        .init(id: "navy", title: Text("Navy")),
        .init(id: "red", title: Text("Red"))
    ], allowsMultiple: true))

    @Test("Choosing an option that stands alone clears the others")
    func exclusiveClearsOthers() {
        var selection = FilterSelection()
        selection.toggleOption("hindi", in: language)
        selection.toggleOption("tamil", in: language)
        let chose = selection.toggleOption("any", in: language)
        #expect(chose)
        #expect(selection.choice(for: language) == .options(["any"]))
        #expect(selection.appliedCount == 1)
    }

    @Test("Choosing another option clears every option that stands alone")
    func otherClearsExclusive() {
        var selection = FilterSelection()
        selection.toggleOption("open", in: language)
        selection.toggleOption("hindi", in: language)
        #expect(selection.choice(for: language) == .options(["hindi"]))
        selection.toggleOption("tamil", in: language)
        #expect(selection.choice(for: language) == .options(["hindi", "tamil"]))
    }

    @Test("One option that stands alone replaces another")
    func exclusiveReplacesExclusive() {
        var selection = FilterSelection()
        selection.toggleOption("any", in: language)
        selection.toggleOption("open", in: language)
        #expect(selection.choice(for: language) == .options(["open"]))
        selection.toggleOption("open", in: language)
        #expect(selection.choice(for: language) == nil)
    }

    @Test("Setting options that can't go together keeps the first in the facet's order, and what goes with it",
          arguments: [
              (["any", "hindi"], ["any"]),
              (["hindi", "open"], ["hindi"]),
              (["tamil", "hindi", "open"], ["hindi", "tamil"]),
              (["open", "any"], ["any"]),
              (["open"], ["open"])
          ])
    func setExclusive(given: [String], kept: [String]) {
        var selection = FilterSelection()
        selection.set(.options(Set(given)), for: language)
        #expect(selection.choice(for: language) == .options(Set(kept)))
    }

    @Test("Fitting to a facet whose option now stands alone keeps the options that can go together")
    func fitToNewlyExclusive() {
        let plain = FilterFacet(id: "language", title: Text("Mother tongue"), kind: .options([
            .init(id: "any", title: Text("Doesn't matter")),
            .init(id: "hindi", title: Text("Hindi")),
            .init(id: "tamil", title: Text("Tamil"))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.toggleOption("hindi", in: plain)
        selection.toggleOption("any", in: plain)
        #expect(selection.choice(for: plain) == .options(["any", "hindi"]))

        let changed = selection.fit(to: [language])
        #expect(changed)
        #expect(selection.choice(for: language) == .options(["any"]))
    }

    @Test("A disabled option that stands alone can't be chosen by a toggle")
    func disabledExclusive() {
        let facet = FilterFacet(id: "language", title: Text("Mother tongue"), kind: .options([
            .init(id: "any", title: Text("Doesn't matter"), isEnabled: false, isExclusive: true),
            .init(id: "hindi", title: Text("Hindi"))
        ], allowsMultiple: true))
        var selection = FilterSelection()
        selection.toggleOption("hindi", in: facet)
        let chose = selection.toggleOption("any", in: facet)
        #expect(!chose)
        #expect(selection.choice(for: facet) == .options(["hindi"]))
    }

    @Test("In a facet that takes one option, an option that stands alone acts like any other")
    func exclusiveInSingleChoice() {
        let facet = FilterFacet(id: "diet", title: Text("Diet"), kind: .options([
            .init(id: "any", title: Text("Doesn't matter"), isExclusive: true),
            .init(id: "veg", title: Text("Vegetarian"))
        ], allowsMultiple: false))
        var selection = FilterSelection()
        selection.toggleOption("veg", in: facet)
        selection.toggleOption("any", in: facet)
        #expect(selection.choice(for: facet) == .options(["any"]))
        selection.toggleOption("veg", in: facet)
        #expect(selection.choice(for: facet) == .options(["veg"]))
    }

    @Test("A list too long for chips says so, and lists aren't searchable unless the app says")
    func searchable() {
        guard case .options(_, _, let isSearchable) = language.kind else {
            Issue.record("The language facet takes options")
            return
        }
        #expect(isSearchable)
        guard case .options(_, _, let isColourSearchable) = colour.kind else {
            Issue.record("The colour facet takes options")
            return
        }
        #expect(!isColourSearchable)
    }
}
