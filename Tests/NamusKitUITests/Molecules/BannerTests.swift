import NamusKitCore
import NamusKitUITesting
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

    @Test("A banner's summary has its tone, which parts it has and when it announces itself")
    func summary() {
        let full = Banner("Offline", message: Text("Retrying"), tone: .warning, isPresented: .constant(true)) {
            Button("Settings") {}
        }
        let announced = BannerSummary(
            tone: .warning,
            hasMessage: true,
            hasActions: true,
            isClosable: true,
            announces: .whenPresented
        )
        #expect(full.summary(announces: .whenPresented, holdsActions: true) == announced)
        let plain = Banner("Saved", tone: .success)
        let quiet = BannerSummary(
            tone: .success,
            hasMessage: false,
            hasActions: false,
            isClosable: false,
            announces: .never
        )
        #expect(plain.summary(announces: .never, holdsActions: false) == quiet)
    }

    /// It told its actions by their type, so actions the app filled with an `if` that's false were logged as there.
    @Test("Actions the app fills with nothing, as an `if` that's false, are written as none, as no actions are")
    func unfilledActions() {
        let showsSettings = false
        let log = ComponentLog()
        _ = Stage(
            Banner(String("Offline"), tone: .warning) {
                if showsSettings {
                    Button(String("Settings")) {}
                }
            }
            .log(log.log)
        )
        _ = Stage(Banner(String("Offline"), tone: .warning) { Button(String("Settings")) {} }.log(log.log))
        let appeared = log.sink.entries.filter { $0.category == BannerEvents.category }.map(\.message)
            .filter { $0.hasPrefix("appeared ") }
        #expect(appeared.count == 2)
        #expect(appeared.first?.contains(" actions=false ") == true)
        #expect(appeared.last?.contains(" actions=true ") == true)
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

    /// The actions drew their own borderless look beside the kit's text button: no focus ring, no shared disabled
    /// colour. They're text buttons in the banner's tone now, whose words must read on the tone's card.
    @Test(
        "A banner's actions are text buttons in its tone, which read on its card, in every tone and theme",
        arguments: Theme.Family.allCases
    )
    func actionsReadOnTheCard(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        for tone in Tone.allCases {
            let banner = Banner(String("Offline"), tone: tone) {
                Button(String("Settings")) {}
            }
            .frame(width: 240)
            let pixels = try ComponentDirection.draw(banner, in: family, direction: .leftToRight)
            let words = palette[tone].text
            #expect(pixels.count(of: words, inColumns: 0..<pixels.width) > 0, "\(family), \(tone)")
            // The card's own colour, a few points inside its leading edge, halfway down.
            let card = pixels.colour(column: (8 + 4) * 2, row: pixels.height / 2)
            #expect(card.alpha == 255, "\(family), \(tone)")
            let ratio = words.contrastRatio(with: card.colour)
            #expect(ratio >= 4.5, "\(family), \(tone): \(ratio)")
        }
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

    @Test("Banners announce themselves when presented, unless a view says otherwise for those below it")
    func announcing() {
        #expect(EnvironmentValues().bannerAnnouncement == .whenPresented)
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        _ = Stage(Banner("Offline", tone: .warning).bannerAnnounces(.never).log(log))
        #expect(sink.entries.map(\.message).contains {
            $0.hasPrefix("appeared") && $0.hasSuffix("announces=never")
        })
    }

    /// What happens to a banner in a test: it appears, leaves the screen while still presented (a list scrolls, a
    /// screen pushes over it, a tab switches), or is hidden by its `isPresented`.
    enum Step {
        case appears, leaves, isHidden
    }

    /// Whether a banner made shown, or hidden where `startsHidden`, announces itself at each appearance in `steps`.
    static func announcements(
        startsHidden: Bool = false,
        _ announcing: BannerAnnouncement,
        _ steps: [Step]
    ) -> [Bool] {
        var presentation = BannerPresentation(startsHidden: startsHidden)
        var announced: [Bool] = []
        for step in steps {
            switch step {
            case .appears: announced.append(presentation.appeared(announcing: announcing))
            case .leaves: presentation.disappeared(isPresented: true)
            case .isHidden: presentation.disappeared(isPresented: false)
            }
        }
        return announced
    }

    /// A banner moved VoiceOver to itself on every appearance, so scrolling it back into a list, going back to its
    /// screen or switching tabs pulled VoiceOver away from where the person was.
    @Test("A banner that comes back into view without being presented again stays quiet", arguments: [
        BannerAnnouncement.whenPresented, .whenFirstShown
    ])
    func reappearingIsQuiet(announcing: BannerAnnouncement) {
        let returns: [Step] = [.leaves, .appears, .leaves, .appears]
        #expect(Self.announcements(announcing, [.appears] + returns).dropFirst() == [false, false])
        #expect(Self.announcements(startsHidden: true, announcing, [.appears] + returns) == [true, false, false])
    }

    @Test("A banner announces itself each time its isPresented turns true, and not when it shows from the start")
    func presenting() {
        let shown = Self.announcements(.whenPresented, [.appears, .isHidden, .appears, .isHidden, .appears])
        #expect(shown == [false, true, true])
        #expect(Self.announcements(startsHidden: true, .whenPresented, [.appears]) == [true])
    }

    @Test("A banner the app asks to announce its first appearance does so once, and again only when presented")
    func firstShown() {
        let steps: [Step] = [.appears, .leaves, .appears, .isHidden, .appears]
        #expect(Self.announcements(.whenFirstShown, steps) == [true, false, true])
    }

    @Test("A banner set never to announce itself stays quiet, presented or not")
    func never() {
        let steps: [Step] = [.appears, .isHidden, .appears, .leaves, .appears]
        #expect(Self.announcements(startsHidden: true, .never, steps) == [false, false, false])
    }

    /// VoiceOver moved to every banner, which takes the person away from what they were reading; a status message
    /// should be spoken where it can be, and VoiceOver moved only where the kit can't read the title back.
    @Test("A banner speaks a title it can read and moves VoiceOver only to a title it can't")
    func cue() {
        #expect(BannerPresentation.cue(spokenTitle: "Offline") == .speak("Offline"))
        #expect(BannerPresentation.cue(spokenTitle: nil) == .moveFocus)
        #expect(Banner(String("Offline")).speaksTitle)
        #expect(Banner(LocalizedStringResource("Offline")).speaksTitle)
        #expect(!Banner(Text(verbatim: "Offline")).speaksTitle)
    }
}
