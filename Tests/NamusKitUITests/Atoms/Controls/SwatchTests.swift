import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

struct SwatchTests {
    private static let baseSide = Theme.Density.regular.controlSide(.regular)

    private static func metrics(borders: Theme.Borders = .standard, displayScale: CGFloat = 2) -> SwatchMetrics {
        SwatchMetrics(
            baseSide: baseSide,
            textScale: 1,
            borders: borders,
            spacing: Theme.Density.regular.spacing,
            displayScale: displayScale
        )
    }

    @Test("A swatch keeps room for its ring around the colour, selected or not")
    func metrics() {
        let metrics = Self.metrics()
        #expect(metrics.faceSide == Self.baseSide)
        #expect(metrics.ringWidth == 2)
        #expect(metrics.gap == 2)
        #expect(metrics.ringInset == 4)
        #expect(metrics.side == Self.baseSide + 8)
    }

    @Test("A swatch grows with larger text, up to half as large again", arguments: [
        (CGFloat(0.8), CGFloat(28)), (1, 28), (1.25, 35), (4, 42), (.infinity, 28)
    ])
    func growth(textScale: CGFloat, faceSide: CGFloat) {
        let metrics = SwatchMetrics(
            baseSide: Self.baseSide,
            textScale: textScale,
            borders: .standard,
            spacing: Theme.Density.regular.spacing,
            displayScale: 2
        )
        #expect(metrics.faceSide == faceSide)
    }

    @Test("Its edge is at least a hairline, and as thick as the theme's edge on what people act on")
    func edgeWidth() {
        #expect(Self.metrics(displayScale: 3).edgeWidth == 1.0 / 3)
        #expect(Self.metrics(borders: .highContrast, displayScale: 3).edgeWidth == 2)
    }

    @Test("The strike's halo is a thin edge wider than the line on each side")
    func strike() {
        let metrics = Self.metrics()
        #expect(metrics.strikeHaloWidth == metrics.strikeWidth + 2)
    }

    @Test("The ring is the accent's text colour, or the kit's disabled colour; the edge is the outline")
    func colours() {
        let palette = Theme.glass.palette(for: .dark)
        let enabled = SwatchLook(isEnabled: true, in: palette)
        #expect(enabled.ring == palette.accent.text)
        #expect(enabled.edge == palette.outline)
        #expect(enabled.strike == palette.secondaryText)
        #expect(enabled.strikeHalo == palette.background)
        #expect(SwatchLook(isEnabled: false, in: palette).ring == palette.secondaryText)
    }

    @Test("Its ring and edge show on every surface, and its strike reads on its halo, for every brand and appearance")
    func coloursShow() {
        for testCase in ContrastCases.cases {
            for isEnabled in [true, false] {
                let look = SwatchLook(isEnabled: isEnabled, in: testCase.palette)
                for surface in testCase.surfaces {
                    #expect(testCase.nonText.isMet(by: look.ring.contrastRatio(with: surface)), "\(testCase.name)")
                    #expect(testCase.nonText.isMet(by: look.edge.contrastRatio(with: surface)), "\(testCase.name)")
                }
                let strike = look.strike.contrastRatio(with: look.strikeHalo)
                #expect(testCase.nonText.isMet(by: strike), "\(testCase.name)")
            }
        }
    }

    /// The entries carried the image's identifier redacted, though the loader seam promises views never log it.
    @Test("A pattern's load is written by how it ended, never with its image; a cancelled one writes nothing")
    func loadEvents() {
        let sink = InMemoryLogSink()
        let events = SwatchEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(events.finished(.loaded(Image(systemName: "photo"))) != nil)
        #expect(events.finished(.failed(LoaderFailure.offline)) == nil)
        #expect(events.finished(.cancelled) == nil)
        #expect(events.finished(.noLoader) == nil)
        #expect(sink.entries.allSatisfy { $0.category == "ui.swatch" })
        // Each entry is its event, and a failure the error's summary: no field names the image.
        #expect(sink.entries.map { "\($0.level) \($0.message.prefix { $0 != " " })" } == [
            "debug imageLoaded", "warning imageLoadFailed", "notice imageLoaderMissing"
        ])
        #expect(sink.entries.map { $0.message.split(separator: " ").dropFirst().map { $0.prefix { $0 != "=" } } } == [
            [], ["error"], []
        ])
    }
}

/// A loader's failure.
private enum LoaderFailure: Error {
    case offline
}
