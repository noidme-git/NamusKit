import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An empty state that shows the app's own picture in place of a symbol, from its asset catalog, drawn at once, or its
/// illustration, loaded through its loader: decoration, which VoiceOver skips, whose square stays empty until the
/// picture shows, smaller at the accessibility text sizes and gone at the largest, so the words keep the room.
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

    @Test("Either picture is decoration: hidden from VoiceOver as a whole, with no action of its own")
    func reading() {
        let loaded = AppliedAccessibilityReading.values(
            in: EmptyState(
                String("No orders yet"),
                illustration: Self.illustration,
                description: Text(verbatim: "Shop now")
            )
            .environment(\.imageLoader, FakeImageLoader(.image))
        )
        let asset = AppliedAccessibilityReading.values(
            in: EmptyState("No orders yet", image: "EmptyOrders", description: Text(verbatim: "Shop now"))
        )
        for applied in [loaded, asset] {
            #expect(applied.last == .hidden, "the picture, outermost, hides what it draws")
            #expect(applied.allSatisfy { $0.actions.isEmpty && $0.activation == nil }, "never a retry button")
        }
    }

    @Test("A picture named in the app's asset catalog, as the system's empty state takes one, never asks the loader")
    func asset() async throws {
        let loader = FakeImageLoader(.image)
        // The loaded one, drawn after it, shows when the drawing's loads have started.
        let drawn = DrawnAccessibility(
            VStack {
                EmptyState("No orders yet", image: "EmptyOrders")
                EmptyState(String("No orders yet"), illustration: Self.illustration)
            }
            .imageLoader(loader)
        )
        for _ in 0..<20 where loader.pixelSizes.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        try #require(!loader.pixelSizes.isEmpty, "the illustration's load started")
        #expect(loader.pixelSizes.count == 1, "only the illustration asked")
    }

    /// The rows drawn above the title, a probe, at `textSize`, with no loader, and how far the middle of what they draw
    /// is from the title's middle, in pixels: the app's picture, all in red, stands for one from its asset catalog,
    /// which a test can't ship.
    static func aboveTitle(
        at textSize: DynamicTypeSize,
        direction: LayoutDirection
    ) throws -> (rows: Int, offset: Double?) {
        let view = EmptyState(
            title: ComponentDirection.probe(ComponentDirection.blue),
            art: .picture(try ComponentDirection.probeImage(ComponentDirection.red)),
            description: nil,
            actions: EmptyView(),
            retry: nil
        )
        .frame(width: 320)
        .environment(\.dynamicTypeSize, textSize)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: direction)
        if textSize < .accessibility5 {
            #expect(!pixels.rows(showing: ComponentDirection.red).isEmpty, "\(textSize): the picture, at once")
        }
        return try aboveTitle(in: pixels)
    }

    /// The rows `pixels` show above the title, a blue probe, and how far the middle of what they show is from the
    /// title's middle, in pixels. A row counts by a pixel drawn in another colour than the title's, so the title's own
    /// soft top edge, its blue over a fraction of a pixel, isn't counted as something above it.
    static func aboveTitle(in pixels: Pixels) throws -> (rows: Int, offset: Double?) {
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

    @Test("While the app's illustration loads, or with no loader, its square stays empty: no pulse and no photo mark")
    func loading() throws {
        func rows(loader: (any ImageLoader)?) throws -> Int {
            let view = EmptyState(ComponentDirection.probe(ComponentDirection.blue), illustration: Self.illustration)
                .frame(width: 320)
                .environment(\.imageLoader, loader)
            return try Self.aboveTitle(in: ComponentDirection.draw(view, in: .solid, direction: .leftToRight)).rows
        }
        #expect(try rows(loader: FakeImageLoader(.image)) == 0, "still loading")
        #expect(try rows(loader: nil) == 0, "no loader")
    }

    /// An empty state titled by a blue probe, with the app's illustration loaded through `loader`, drawn and kept
    /// drawn until the illustration's load is at `stage`, as it tells the kit's controls through
    /// `LoadedImageStageKey`; its log line comes before the picture's state changes, so it's no sign of that.
    static func drawnLoad(until stage: LoadedImageStage, loader: FakeImageLoader) async throws -> DrawnAccessibility {
        let heard = HeldValue<LoadedImageStage?>(nil)
        let drawn = DrawnAccessibility(
            EmptyState(ComponentDirection.probe(ComponentDirection.blue), illustration: Self.illustration)
                .frame(width: 320)
                .imageLoader(loader)
                .overlayPreferenceValue(LoadedImageStageKey.self) { reported -> Color in
                    heard.value = reported
                    return Color.clear
                },
            theme: .solid
        )
        for _ in 0..<20 where heard.value != stage {
            await Task.yield()
            drawn.redraw()
        }
        try #require(heard.value == stage, "the load reached \(stage)")
        return drawn
    }

    @Test("A failed illustration leaves its square empty and offers no Try Again inside what VoiceOver skips")
    func failedLoad() async throws {
        let drawn = try await Self.drawnLoad(until: .failed, loader: FakeImageLoader(.failure))
        let pixels = try #require(drawn.draw().flatMap { Pixels($0) })
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "no button VoiceOver can't reach")
        #expect(drawn.applied.last == .hidden, "the illustration, outermost, stays hidden")
        #expect(try Self.aboveTitle(in: pixels).rows == 0, "no failure mark on a screen that says nothing is here")
    }

    @Test("Once loaded, the illustration shows in its square")
    func loaded() async throws {
        let drawn = try await Self.drawnLoad(until: .loaded, loader: FakeImageLoader(.image))
        let pixels = try #require(drawn.draw().flatMap { Pixels($0) })
        #expect(try Self.aboveTitle(in: pixels).rows > 0)
    }

    @Test(
        "Drawn at once above the title, centred; smaller at the accessibility sizes; gone at the largest",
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

    @Test("Showing either writes what any empty state writes, never the picture's name or the reference")
    func log() {
        let log = ComponentLog()
        _ = Stage(EmptyState(String("No orders yet"), illustration: Self.illustration).log(log.log))
        _ = Stage(EmptyState(String("No orders yet"), image: "empty-orders-asset").log(log.log))
        #expect(log.sink.entries.filter { $0.category == EmptyStateEvents.category }.map(\.message) == [
            "appeared kind=empty description=false actions=false",
            "disappeared",
            "appeared kind=empty description=false actions=false",
            "disappeared"
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(Self.illustration.id) })
        #expect(!log.sink.entries.contains { $0.message.contains("empty-orders-asset") })
    }

    @Test(
        "A title in each script shows whole under the illustration, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            EmptyState(title, illustration: Self.illustration, description: Text(verbatim: sample.label))
        }
    }
}
