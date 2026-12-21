import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An empty state that shows the app's illustration in place of a symbol: decoration, which VoiceOver skips, smaller at
/// the accessibility text sizes and gone at the largest, so the words keep the room.
@MainActor
struct EmptyStateIllustrationTests {
    static let illustration = ImageReference(id: "empty-orders-illustration")

    /// The solid theme resolved at `textSize`.
    static func theme(at textSize: DynamicTypeSize) -> ResolvedTheme {
        ResolvedTheme(theme: .solid, settings: AccessibilityPreferences(dynamicTypeSize: textSize))
    }

    @Test("The illustration is 160 points at the regular sizes, half at the accessibility sizes, none at the largest")
    func side() throws {
        try #require(Self.theme(at: .large).density.scale == 1)
        let tokens = EmptyStateTokens()
        #expect(EmptyStateLook.illustrationSide(tokens, in: Self.theme(at: .xSmall)) == 160)
        #expect(EmptyStateLook.illustrationSide(tokens, in: Self.theme(at: .large)) == 160)
        #expect(EmptyStateLook.illustrationSide(tokens, in: Self.theme(at: .xxxLarge)) == 160)
        #expect(EmptyStateLook.illustrationSide(tokens, in: Self.theme(at: .accessibility1)) == 80)
        #expect(EmptyStateLook.illustrationSide(tokens, in: Self.theme(at: .accessibility4)) == 80)
        #expect(EmptyStateLook.illustrationSide(tokens, in: Self.theme(at: .accessibility5)) == nil)
    }

    @Test("Its side comes from its tokens over the theme's, at the density, halved and dropped as the default is")
    func tokens() throws {
        try #require(Self.theme(at: .large).density.scale == 1)
        let custom = EmptyStateTokens(illustrationSide: 120)
        #expect(EmptyStateLook.illustrationSide(custom, in: Self.theme(at: .large)) == 120)
        #expect(EmptyStateLook.illustrationSide(custom, in: Self.theme(at: .accessibility2)) == 60)
        #expect(EmptyStateLook.illustrationSide(custom, in: Self.theme(at: .accessibility5)) == nil)
        var comfortable = Theme.solid
        comfortable.density = .comfortable
        let roomy = ResolvedTheme(theme: comfortable, settings: .standard)
        #expect(EmptyStateLook.illustrationSide(EmptyStateTokens(), in: roomy) == 200)
        let merged = EmptyStateTokens(failureSymbol: "wifi.slash")
            .overridden(by: EmptyStateTokens(illustrationSide: 96))
        #expect(merged == EmptyStateTokens(failureSymbol: "wifi.slash", illustrationSide: 96))
    }

    @Test("The illustration is decoration: hidden from VoiceOver as a whole, with no action of its own")
    func reading() {
        let applied = AppliedAccessibilityReading.values(
            in: EmptyState(String("No orders yet"), image: Self.illustration, description: Text(verbatim: "Shop now"))
                .environment(\.imageLoader, FakeImageLoader(.image))
        )
        #expect(applied.last == .hidden, "the illustration, outermost, hides what it draws")
        #expect(applied.allSatisfy { $0.actions.isEmpty && $0.activation == nil }, "never a retry button")
    }

    /// The rows drawn above the title, a probe, at `textSize`, and how far the middle of what they draw is from the
    /// title's middle, in pixels. A row counts by a pixel drawn in another colour than the title's, so the title's own
    /// soft top edge, its blue over a fraction of a pixel, isn't counted as something above it; the illustration, still
    /// loading, draws its placeholder.
    static func aboveTitle(
        at textSize: DynamicTypeSize,
        direction: LayoutDirection
    ) throws -> (rows: Int, offset: Double?) {
        let view = EmptyState(ComponentDirection.probe(ComponentDirection.blue), image: Self.illustration)
            .frame(width: 320)
            .environment(\.imageLoader, FakeImageLoader(.image))
            .environment(\.dynamicTypeSize, textSize)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: direction)
        let titleTop = try #require(pixels.rows(showing: ComponentDirection.blue).first, "the title draws")
        let title = try #require(pixels.centreColumn(of: ComponentDirection.blue))
        func drawn(column: Int, row: Int) -> Bool {
            let pixel = pixels.colour(column: column, row: row)
            return pixel.alpha > 0 && !pixel.colour.isClose(to: ComponentDirection.blue)
        }
        let rows = (0..<titleTop).filter { row in (0..<pixels.width).contains { drawn(column: $0, row: row) } }
        let columns = (0..<pixels.width).filter { column in rows.contains { drawn(column: column, row: $0) } }
        guard let first = columns.first, let last = columns.last else { return (rows.count, nil) }
        return (rows.count, abs(Double(first + last) / 2 - title))
    }

    @Test(
        "Above the title, centred, at the regular sizes; smaller at the accessibility sizes; gone at the largest",
        arguments: ComponentDirection.directions
    )
    func drawn(direction: LayoutDirection) throws {
        let regular = try Self.aboveTitle(at: .large, direction: direction)
        let accessibility = try Self.aboveTitle(at: .accessibility2, direction: direction)
        let largest = try Self.aboveTitle(at: .accessibility5, direction: direction)
        #expect(regular.rows > accessibility.rows, "\(direction)")
        #expect(accessibility.rows > 0, "\(direction)")
        #expect(largest.rows == 0, "\(direction): the words keep the room")
        #expect(try #require(regular.offset) <= 4, "\(direction): centred over the title")
    }

    @Test("Showing it writes what any empty state writes; never the illustration's identifier")
    func log() {
        let log = ComponentLog()
        _ = Stage(EmptyState(String("No orders yet"), image: Self.illustration).log(log.log))
        #expect(log.sink.entries.filter { $0.category == EmptyStateEvents.category }.map(\.message) == [
            "appeared kind=empty description=false actions=false"
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(Self.illustration.id) })
    }

    @Test(
        "A title in each script shows whole under the illustration, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            EmptyState(title, image: Self.illustration, description: Text(verbatim: sample.label))
        }
    }
}
