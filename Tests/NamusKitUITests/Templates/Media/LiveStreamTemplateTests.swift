import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The stream screen: the app's header at the top, read first; its pinned product over its chat at the bottom, over
/// the stream, while it's live or ended, and its list of what's coming before it starts; what it writes of its phase,
/// of a product opened and of a reminder; in both directions and at the largest text size.
@MainActor
struct LiveStreamTemplateTests {
    typealias Written = LogCoverageTests.Written

    /// A stream screen in `phase` whose header is the red probe and its chat the blue one; its upcoming list a word of
    /// the app's.
    static func stream(_ phase: StreamPhase = .live) -> some View {
        LiveStreamTemplate(phase: phase) {
            Color.black
        } header: {
            ComponentDirection.probe(ComponentDirection.red)
        } chat: {
            ComponentDirection.probe(ComponentDirection.blue)
        } upcoming: { _ in
            Text(verbatim: LogCoverageTests.appText)
        }
        .frame(width: 390, height: 640)
    }

    @Test("Drawn, the header sits at the top and the chat at the bottom", arguments: ComponentDirection.directions)
    func headerAboveChat(direction: LayoutDirection) throws {
        let pixels = try ComponentDirection.draw(Self.stream(), in: .solid, direction: direction)
        let header = try #require(pixels.rows(showing: ComponentDirection.red).last)
        let chat = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(header < pixels.height / 2)
        #expect(chat > pixels.height / 2)
    }

    @Test("The chat and the pinned product show while it's live and once it's ended; before it starts, what's coming")
    func showsChat() {
        #expect(LiveStreamTemplateLook.showsChat(.live))
        #expect(LiveStreamTemplateLook.showsChat(.ended))
        #expect(!LiveStreamTemplateLook.showsChat(.upcoming))
    }

    @Test("Drawn before it starts, what's coming shows in the chat's place", arguments: StreamPhase.allCases)
    func upcomingInPlaceOfChat(phase: StreamPhase) throws {
        let view = LiveStreamTemplate(phase: phase) {
            Color.black
        } header: {
            EmptyView()
        } pinned: { _ in
            ComponentDirection.probe(ComponentDirection.red)
        } chat: {
            ComponentDirection.probe(ComponentDirection.red)
        } upcoming: { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 390, height: 640)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        #expect(pixels.rows(showing: ComponentDirection.red).isEmpty == (phase == .upcoming))
        #expect(pixels.rows(showing: ComponentDirection.blue).isEmpty == (phase != .upcoming))
    }

    @Test("Drawn, the pinned product sits above the chat", arguments: ComponentDirection.directions)
    func pinnedAboveChat(direction: LayoutDirection) throws {
        let view = LiveStreamTemplate(phase: .live) {
            Color.black
        } header: {
            EmptyView()
        } pinned: { _ in
            ComponentDirection.probe(ComponentDirection.red)
        } chat: {
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 390, height: 640)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: direction)
        let pinned = try #require(pixels.rows(showing: ComponentDirection.red).last)
        let chat = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(pinned < chat)
    }

    /// A stream whose long chat, drawn blue, fills what it's given, at `textSize`, in `theme`.
    static func longChat(textSize: DynamicTypeSize = .large, theme: Theme = .solid) -> some View {
        LiveStreamTemplate(phase: .live) {
            Color.black
        } header: {
            EmptyView()
        } chat: {
            ScrollView {
                Color(ComponentDirection.blue)
                    .frame(maxWidth: .infinity, minHeight: 2_000)
            }
        }
        .frame(width: 390, height: 640)
        .theme(theme)
        .environment(\.dynamicTypeSize, textSize)
    }

    /// The share was a number of the template's own, two fifths at every text size, outside the theme: at the largest
    /// sizes a pinned product and a composer were squeezed into it.
    @Test(
        "A long chat takes at most the theme's share of a panel, the larger one at accessibility sizes",
        arguments: [(DynamicTypeSize.large, 0.5), (.accessibility5, 0.75)]
    )
    func chatTakesThemesShare(textSize: DynamicTypeSize, share: Double) throws {
        let pixels = try ComponentDirection.draw(Self.longChat(textSize: textSize), in: .solid, direction: .leftToRight)
        let chat = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        // Drawn at two pixels a point inside eight points of room: the screen's rows are 16 to 1296.
        let (top, height) = (16.0, 1_280.0)
        let panelTop = top + height * (1 - share)
        // The bar's own margin above the chat, and a few pixels for rounding.
        let margin = 2 * Theme.Family.solid.theme.spacing.small + 8
        #expect(Double(chat) >= panelTop - 2, "the chat from \(chat), the panel from \(panelTop)")
        #expect(Double(chat) <= panelTop + margin, "the chat from \(chat), the panel from \(panelTop)")
    }

    @Test("The chat's share is the app's theme's")
    func chatShareFromTheme() throws {
        var theme = Theme.solid
        theme.layout.panelShare = 0.25
        let pixels = try ComponentDirection.draw(Self.longChat(theme: theme), in: .solid, direction: .leftToRight)
        let chat = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(Double(chat) >= 16 + 1_280 * 0.75 - 2, "the chat from \(chat)")
    }

    /// The doc said the chat was a group of its own, but it sat in the bottom bar's one container with the pinned
    /// product, so a swipe went from the card straight into the messages.
    @Test("VoiceOver reads the header first, the stream as the app's player makes it, then the chat as a group")
    func readingOrder() {
        let applied = AppliedAccessibilityReading.values(in: Self.stream())
        #expect(applied.contains(TemplateStageLook.chrome(isShown: true, readsFirst: true)))
        #expect(applied.contains(TemplateStageLook.chrome(isShown: true)))
        #expect(applied.contains(TemplateFrameLook.frame))
        // One container more than before it starts, when there's no chat: the chat's own.
        let containers = { (values: [ViewAccessibility]) in
            values.count { $0 == LiveStreamTemplateLook.chatAccessibility }
        }
        let upcoming = AppliedAccessibilityReading.values(in: Self.stream(.upcoming))
        #expect(containers(applied) == containers(upcoming) + 1)
        #expect(LiveStreamTemplateLook.chatAccessibility.element == .container)
    }

    @Test("It writes its phase at notice as it shows and as it changes, and goes, never the app's words")
    func writesPhase() {
        let log = ComponentLog()
        func stream(_ phase: StreamPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                Self.stream(phase)
            }
            .log(log.log)
        }
        let stage = Stage(stream(.upcoming))
        stage.show(stream(.live))
        stage.show(stream(.ended))
        stage.show(stream(.ended, isShown: false))
        let own = log.sink.entries.filter { $0.category == LiveStreamTemplateEvents.category }.map(Written.init)
        #expect(own.filter { $0.message.hasPrefix("streamShown") } == [
            Written(.notice, "streamShown phase=upcoming"),
            Written(.notice, "streamShown phase=live"),
            Written(.notice, "streamShown phase=ended")
        ])
        #expect(own.filter { !$0.message.hasPrefix("streamShown") } == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("What's pinned, opened through the proxy, is written at info under the slot's name, then opened by the app")
    func pinnedOpened() {
        let log = ComponentLog()
        let opened = HeldValue(false)
        let proxy = LiveStreamProxy(events: LiveStreamTemplateEvents(log: log.log))
        proxy.openPinned {
            opened.value = true
        }
        #expect(opened.value)
        #expect(log.written == [Written(.info, "pinnedOpened")])
    }

    @Test("A reminder turned on or off through the proxy is written once a change, with its state, then kept")
    func reminderToggled() {
        let log = ComponentLog()
        let reminds = HeldValue(false)
        let proxy = LiveStreamProxy(events: LiveStreamTemplateEvents(log: log.log))
        let reminder = proxy.reminder(isOn: reminds.binding)
        reminder.wrappedValue = true
        reminder.wrappedValue = true
        reminder.wrappedValue = false
        #expect(!reminds.value)
        #expect(log.written == [
            Written(.info, "reminderToggled isOn=true"),
            Written(.info, "reminderToggled isOn=false")
        ])
    }

    @Test("At the largest text size the header still sits above the chat, the chat at the bottom")
    func largestText() throws {
        let view = Self.stream().environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        let header = try #require(pixels.rows(showing: ComponentDirection.red).last)
        let chat = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(header < chat)
        #expect(chat > pixels.height / 2)
    }
}
