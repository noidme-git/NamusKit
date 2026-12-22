import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A row of tabs that always keeps one chosen: chips by default, or titles over a line that slides to the chosen one
/// and fades there with Reduce Motion; each tab a button read by its title, selected while chosen, with its count and
/// its place; one scrolling row at every text size, from the leading edge.
@MainActor
struct TabStripTests {
    static let tabs = ["All", "Fruit", "Vegetables", "Dairy", "Bakery", "Snacks"]

    /// The tab an app keeps chosen, counting how often it's set.
    @MainActor
    final class Chosen {
        var tab: String {
            didSet { changes += 1 }
        }
        var changes = 0

        init(_ tab: String) {
            self.tab = tab
        }

        var binding: Binding<String> {
            Binding(get: { self.tab }, set: { self.tab = $0 })
        }
    }

    /// The counts the tests show: twelve on "Fruit", none on the others.
    static let counts = ["Fruit": 12]

    /// Whether `applied` holds a value read as `reading` is: the same words, in English, and the same structure.
    static func contains(_ applied: [ViewAccessibility], readingAs reading: ViewAccessibility) -> Bool {
        applied.contains {
            AccessibilityWords($0) == AccessibilityWords(reading)
                && AccessibilityStructure($0) == AccessibilityStructure(reading)
        }
    }

    @Test("Choosing a tab moves the choice to it and writes its place; the chosen tab stays chosen, writing nothing")
    func choosing() {
        let chosen = Chosen("All")
        let log = ComponentLog()
        let write = TabStripEvents(log: log.log).chosen
        #expect(TabStripLook.choose(2, in: Self.tabs, selection: chosen.binding, writeChoice: write))
        #expect(chosen.tab == "Vegetables")
        #expect(!TabStripLook.choose(2, in: Self.tabs, selection: chosen.binding, writeChoice: write), "never cleared")
        #expect(!TabStripLook.choose(9, in: Self.tabs, selection: chosen.binding, writeChoice: write), "no such tab")
        #expect(chosen.tab == "Vegetables")
        #expect(chosen.changes == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen index=2")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Vegetables") })
    }

    @Test("VoiceOver reads a tab as a button by its title, selected while it's chosen, then its count and its place")
    func reading() throws {
        let fruit = Text(verbatim: "Fruit")
        let chosen = TabStripLook.tabAccessibility(title: fruit, count: 12, index: 1, of: 6, isChosen: true)
        #expect(chosen.element == .ignoringParts)
        #expect(chosen.label == .words(.given(fruit)))
        #expect(chosen.traits == [.isButton, .isSelected])
        #expect(chosen.inputLabels == [.given(fruit)], "Voice Control answers to the title")
        #expect(chosen.activation != nil, "activating it chooses it")
        #expect(try #require(chosen.value).spokenEnglish == "12, 2 of 6")
        let dairy = TabStripLook.tabAccessibility(
            title: Text(verbatim: "Dairy"),
            count: nil,
            index: 3,
            of: 6,
            isChosen: false
        )
        #expect(dairy.traits == .isButton)
        #expect(try #require(dairy.value).spokenEnglish == "4 of 6")
        #expect(TabStripLook.accessibility.element == .container, "the tabs keep their own elements")
    }

    @Test("Drawn, each tab is a kit button read by its title, count and place; only the chosen chip is selected",
          arguments: TabStrip<String>.Style.allCases)
    func drawn(style: TabStrip<String>.Style) {
        let strip = TabStrip(selection: .constant("Fruit"), tabs: Self.tabs, style: style, counts: Self.counts) {
            Text(verbatim: $0)
        }
        let applied = AppliedAccessibilityReading.values(in: strip)
        #expect(applied.contains(TabStripLook.accessibility))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count == Self.tabs.count)
        for (index, tab) in Self.tabs.enumerated() {
            let reading = TabStripLook.tabAccessibility(
                title: Text(verbatim: tab),
                count: Self.counts[tab],
                index: index,
                of: Self.tabs.count,
                isChosen: tab == "Fruit"
            )
            #expect(Self.contains(applied, readingAs: reading), "\(tab)")
        }
        let selectedChips = applied.filter { $0 == ChipLook(isSelected: true).titleAccessibility }.count
        #expect(selectedChips == (style == .chips ? 1 : 0))
    }

    @Test("Activating a tab, as VoiceOver and Voice Control do, chooses it as a tap does")
    func activates() throws {
        let chosen = Chosen("All")
        let log = ComponentLog()
        let strip = TabStrip(selection: chosen.binding, tabs: Self.tabs) { Text(verbatim: $0) }
            .log(log.log)
        try DrawnAccessibility(strip).activate(named: "Dairy")
        #expect(chosen.tab == "Dairy")
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen index=3")])
    }

    @Test("The line slides in the theme's motion and fades with Reduce Motion; the chosen title is also heavier")
    func line() {
        #expect(TabStripLook.slides(.standard))
        #expect(TabStripLook.slides(.calm))
        #expect(TabStripLook.slides(.expressive))
        #expect(!TabStripLook.slides(.reduced))
        #expect(TabStripLook.titleLook(isChosen: true) == TextRole.emphasis.look)
        #expect(TabStripLook.titleLook(isChosen: false).coloring == .secondary)
        #expect(TabStripLook.titleLook(isChosen: false).role == .body)
    }

    /// The chosen title is heavier, so it grew a few points as the choice moved to it, and every tab after it moved
    /// with it, under the line's slide.
    @Test("Underlined, choosing a tab moves no other: each title keeps the room of its heavier, chosen look")
    func titlesKeepTheirRoom() throws {
        let probe = ComponentDirection.blue
        func probeColumn(chosen: Int) throws -> Double {
            let strip = TabStrip(selection: .constant(chosen), tabs: [0, 1, 2], style: .underline) { tab in
                tab == 1 ? ComponentDirection.probe(probe) : Text(verbatim: "Wide words")
            }
            .frame(width: 400)
            let pixels = try ComponentDirection.draw(strip, in: .solid, direction: .leftToRight)
            return try #require(pixels.centreColumn(of: probe))
        }
        // The tab between them is chosen in neither: only the first tab's choice could move it.
        #expect(try probeColumn(chosen: 0) == probeColumn(chosen: 2))
    }

    @Test("Underlined, a line in the accent sits under the chosen tab's title, and no other", arguments: [0, 1])
    func underline(chosen: Int) throws {
        let accent = Theme.solid.palette(for: .light).accent.text
        let probes = [ComponentDirection.red, ComponentDirection.blue]
        let strip = TabStrip(selection: .constant(chosen), tabs: [0, 1], style: .underline) {
            ComponentDirection.probe(probes[$0])
        }
        .frame(width: 300)
        let pixels = try ComponentDirection.draw(strip, in: .solid, direction: .leftToRight)
        let line = try #require(pixels.centreColumn(of: accent), "the line draws")
        let title = try #require(pixels.centreColumn(of: probes[chosen]))
        let other = try #require(pixels.centreColumn(of: probes[1 - chosen]))
        #expect(abs(line - title) < abs(line - other))
        let lineTop = try #require(pixels.rows(showing: accent).min())
        let titleBottom = try #require(pixels.rows(showing: probes[chosen]).max())
        #expect(lineTop > titleBottom, "under the title")
    }

    @Test("The first tab sits at the leading edge in both directions, in each style",
          arguments: TabStrip<Int>.Style.allCases, ComponentDirection.directions)
    func mirrors(style: TabStrip<Int>.Style, direction: LayoutDirection) throws {
        let probes = [ComponentDirection.red, ComponentDirection.blue]
        let strip = TabStrip(selection: .constant(0), tabs: [0, 1], style: style) {
            ComponentDirection.probe(probes[$0])
        }
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: strip.frame(width: 300),
            family: .solid,
            direction: direction
        )
    }

    /// On the Mac text doesn't grow with Dynamic Type, so this holds there either way; it proves that the row keeps
    /// one line, and switches to no other layout, at the accessibility sizes.
    @Test("At the accessibility text sizes the tabs stay side by side, on one row that scrolls",
          arguments: TabStrip<Int>.Style.allCases)
    func accessibilitySizes(style: TabStrip<Int>.Style) throws {
        let probes = [ComponentDirection.red, ComponentDirection.blue]
        let strip = TabStrip(selection: .constant(0), tabs: [0, 1], style: style) {
            ComponentDirection.probe(probes[$0], squares: 1)
        }
        .frame(width: 400)
        .environment(\.dynamicTypeSize, .accessibility3)
        let pixels = try ComponentDirection.draw(strip, in: .solid, direction: .leftToRight)
        let red = Set(pixels.rows(showing: ComponentDirection.red))
        let blue = Set(pixels.rows(showing: ComponentDirection.blue))
        #expect(!red.isEmpty && !red.isDisjoint(with: blue), "on one row")
        let redColumn = try #require(pixels.centreColumn(of: ComponentDirection.red))
        let blueColumn = try #require(pixels.centreColumn(of: ComponentDirection.blue))
        #expect(redColumn < blueColumn, "side by side")
    }

    @Test("It draws inside its frame in every theme and both directions, in each style",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let strips = VStack {
            TabStrip(selection: .constant("Fruit"), tabs: Self.tabs, counts: Self.counts) { Text(verbatim: $0) }
            TabStrip(selection: .constant("Fruit"), tabs: Self.tabs, style: .underline, counts: Self.counts) {
                Text(verbatim: $0)
            }
        }
        try ComponentDirection.expectDraws(strips, width: 300, height: 140, family: family, direction: direction)
    }
}
