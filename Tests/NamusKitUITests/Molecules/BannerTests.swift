import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct BannerTests {
    @Test("The close button sets its binding to false, whatever the motion", arguments: Theme.MotionStyle.allCases)
    func closeDismisses(motion: Theme.MotionStyle) {
        let presentation = Presentation()
        let isPresented = Binding(get: { presentation.isPresented }, set: { presentation.isPresented = $0 })
        BannerCloseButton.close(isPresented, motion: motion, events: BannerEvents(log: .disabled))
        #expect(presentation.isPresented == false)
        #expect(presentation.changes == 1)
    }

    @Test("Closing a banner writes that a person closed it, once, at info")
    func closeLogs() {
        let sink = InMemoryLogSink()
        let events = BannerEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        BannerCloseButton.close(.constant(true), motion: .standard, events: events)
        #expect(sink.entries.map(\.level) == [.info])
        #expect(sink.entries.map(\.message) == ["closed"])
    }

    @Test("A banner's summary has its tone, which parts it has and whether it announces itself")
    func summary() {
        let full = Banner("Offline", message: Text("Retrying"), tone: .warning, isPresented: .constant(true)) {
            Button("Settings") {}
        }
        #expect(
            full.summary(announces: true)
                == BannerSummary(tone: .warning, hasMessage: true, hasActions: true, isClosable: true, announces: true)
        )
        let plain = Banner("Saved", tone: .success)
        let quiet = BannerSummary(
            tone: .success,
            hasMessage: false,
            hasActions: false,
            isClosable: false,
            announces: false
        )
        #expect(plain.summary(announces: false) == quiet)
    }

    /// The X was a small glyph in the secondary text colour. It's the kit's borderless icon button now, small, in the
    /// banner's tone: the banner's default look, which its documentation records.
    @Test("The close button is the kit's small borderless icon button, drawn in the banner's tone")
    func closeButtonLook() throws {
        func drawn(_ button: some View) throws -> Pixels {
            let view = button.theme(.solid).environment(\.colorScheme, .light)
            let image = try #require(OffscreenDrawing.image(of: view))
            return try #require(Pixels(image))
        }
        func iconButton() -> IconButton {
            IconButton(String("Close"), systemImage: "xmark", style: .borderless(.warning)) {}
        }
        let close = try drawn(BannerCloseButton(isPresented: .constant(true), tone: .warning))
        let small = try drawn(iconButton().controlSize(.small))
        let regular = try drawn(iconButton())
        #expect(close.width == small.width && close.height == small.height)
        #expect(close.width < regular.width)
        let palette = Theme.solid.palette(for: .light)
        let toned = close.count(of: palette.warning.text, inColumns: 0..<close.width)
        #expect(toned > 0)
        #expect(close.count(of: palette.secondaryText, inColumns: 0..<close.width) == 0)
    }
}

/// Where a test keeps a banner's `isPresented`, counting how often it's set.
@MainActor
private final class Presentation {
    var isPresented = true {
        didSet { changes += 1 }
    }
    var changes = 0
}

@MainActor
struct BannerAccessibilityTests {
    /// A label on the group was read as focus entered it, and then the title, its first element: the title twice.
    @Test("VoiceOver reads a banner as a group with no label of its own, whose words and buttons keep their elements")
    func reading() {
        let accessibility = Banner<EmptyView>.accessibility
        #expect(accessibility.element == .container)
        #expect(accessibility.label == .own)
        #expect(accessibility.value == nil)
        #expect(!accessibility.isHidden)
    }

    /// A banner that appeared was never announced, so VoiceOver users didn't hear that the connection dropped.
    @Test("A banner's title and message are one element, which VoiceOver moves to as the banner appears")
    func words() {
        let words = AppliedAccessibilityReading.values(in: Banner("Offline", message: Text(verbatim: "Retrying")))
        #expect(words.contains(Banner<EmptyView>.wordsAccessibility))
        #expect(Banner<EmptyView>.wordsAccessibility.element == .combined)
        #expect(Banner<EmptyView>.wordsAccessibility.label == .own)
    }

    @Test("Banners announce themselves unless a view turns it off for those below it")
    func announcing() {
        #expect(EnvironmentValues().bannerAnnounces)
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        _ = Stage(Banner("Offline", tone: .warning).bannerAnnounces(false).log(log))
        #expect(sink.entries.map(\.message).contains {
            $0.hasPrefix("appeared") && $0.hasSuffix("announces=false")
        })
    }
}
