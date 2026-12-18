import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation template: where its jumps go, when people count as at the newest, what it writes, the composer
/// and the selection bar taking turns, the jump button kept away from the newest, where the timeline opens and when
/// it works that out, its requests for older items, its backdrop and banners, the items' direction, and its layout at
/// the largest text size.
///
/// Where a long timeline scrolls to can't be seen off screen: no host draws a scroll view's bottom anchor or a lazy
/// stack's far items there. The opening position is checked as a value, and that it's worked out once the items are
/// there by the jump button the timeline asks for while it's away from the newest; scrolling is left to a device.
@MainActor
struct ConversationTemplateTests {
    @Test("A jump goes to the newest item, the first unread or a given item, only where the timeline holds it")
    func destinations() {
        let items = [1, 2, 3]
        #expect(ConversationTemplateLook.destination(of: .newest, in: items, unread: nil) == 3)
        #expect(ConversationTemplateLook.destination(of: .unread, in: items, unread: 2) == 2)
        #expect(ConversationTemplateLook.destination(of: .unread, in: items, unread: nil) == nil)
        #expect(ConversationTemplateLook.destination(of: .unread, in: items, unread: 9) == nil)
        #expect(ConversationTemplateLook.destination(of: .item(1), in: items, unread: nil) == 1)
        #expect(ConversationTemplateLook.destination(of: .item(9), in: items, unread: nil) == nil)
        #expect(ConversationTemplateLook.destination(of: .newest, in: [Int](), unread: nil) == nil)
    }

    @Test("People are at the newest while the timeline's foot is in view, give or take the tolerance")
    func atNewest() {
        #expect(ConversationTemplateLook.isAtNewest(visibleBottom: 1_000, contentHeight: 1_000, tolerance: 24))
        #expect(ConversationTemplateLook.isAtNewest(visibleBottom: 980, contentHeight: 1_000, tolerance: 24))
        #expect(!ConversationTemplateLook.isAtNewest(visibleBottom: 900, contentHeight: 1_000, tolerance: 24))
        // A timeline shorter than the screen is all in view.
        #expect(ConversationTemplateLook.isAtNewest(visibleBottom: 844, contentHeight: 300, tolerance: 24))
    }

    @Test("The timeline opens at the first unread where it holds it, else at its foot; each jump lands as it should")
    func openingAndAnchors() {
        #expect(ConversationTemplateLook.opening(unread: 2, in: [1, 2, 3]).viewID(type: Int.self) == 2)
        #expect(ConversationTemplateLook.opening(unread: 9, in: [1, 2, 3]).edge == .bottom)
        #expect(ConversationTemplateLook.opening(unread: nil, in: [1, 2, 3]).edge == .bottom)
        #expect(ConversationJump<Int>.newest.anchor == .bottom)
        #expect(ConversationJump<Int>.unread.anchor == .top)
        #expect(ConversationJump.item(7).anchor == .center)
    }

    @Test("The timeline opens at the first unread the app gives once its items are there, not where loading left it")
    func opensOnceLoaded() {
        func conversation(_ phase: ContentPhase, items: [Int], unread: Int?, jumps: JumpAsks) -> some View {
            ConversationTemplate(items: items, unread: unread, phase: phase) { item, _ in
                Text(verbatim: "Message \(item)")
            } jump: { scroll in
                jumps.ask(scroll)
            }
            .frame(width: 390, height: 844)
        }
        // The app knows its first unread before the items arrive: loading, the timeline holds none of them.
        let atUnread = JumpAsks()
        let stage = Stage(conversation(.loading, items: [], unread: 2, jumps: atUnread))
        stage.show(conversation(.loaded, items: [1, 2, 3], unread: 2, jumps: atUnread))
        #expect(atUnread.asked > 0, "it opens at the first unread, away from the newest, so it asks for the button")
        let atNewest = JumpAsks()
        let newest = Stage(conversation(.loading, items: [], unread: nil, jumps: atNewest))
        newest.show(conversation(.loaded, items: [1, 2, 3], unread: nil, jumps: atNewest))
        #expect(atNewest.asked == 0, "with nothing unread it opens at the newest, where the button stays hidden")
    }

    @Test("An item that arrives while older items load neither cancels the request nor starts another until it ends")
    func olderRequestRunsOn() async {
        let sink = InMemoryLogSink()
        let gate = LoadGate()
        let loadOlder: @MainActor () async -> Void = { await gate.load() }
        func conversation(_ items: [Int]) -> some View {
            ConversationTemplate(items: items, loadOlder: loadOlder) { item, _ in
                Text(verbatim: "\(LogCoverageTests.appText) \(item)")
            }
            .frame(width: 390, height: 844)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        }
        func requests() -> [String] {
            sink.entries.filter { entry in
                entry.category == ConversationTemplateEvents.category && entry.message.hasPrefix("loadMoreRequested")
            }
            .map(\.message)
        }
        let stage = Stage(conversation([1, 2]))
        await settle()
        stage.show(conversation([1, 2, 3]))
        await settle()
        #expect(requests() == ["loadMoreRequested request=1"], "none while the first runs")
        gate.open()
        await settle()
        // The first came back with an item more and the top still in view: the follow-up, which brings nothing.
        #expect(requests() == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
        #expect(gate.started == 2)
        #expect(gate.finished == 2)
        #expect(gate.cancelled == 0)
    }

    @Test(
        "The app's backdrop is behind the conversation in every phase, loading and empty too, as one wallpaper",
        arguments: [ContentPhase.loading, .empty, .loaded]
    )
    func backdropInEveryPhase(phase: ContentPhase) throws {
        let conversation = ConversationTemplate(items: phase == .loaded ? [1] : [], phase: phase) { _, _ in
            Text(verbatim: "Hello")
        } backdrop: {
            Color(ComponentDirection.red)
        }
        .frame(width: 390, height: 844)
        let pixels = try TemplateDrawing.draw(conversation)
        #expect(pixels.columnSpan(showing: ComponentDirection.red) == 0...389, "\(phase)")
    }

    @Test("Its banners lie across the whole width under the navigation bar, as bars, as the offline bar does")
    func bannersAsBars() throws {
        let conversation = ConversationTemplate(items: [1]) { _, _ in
            Text(verbatim: "Hello")
        } banners: {
            BannerStyleProbe()
        }
        .frame(width: 390, height: 844)
        let pixels = try TemplateDrawing.draw(conversation)
        #expect(pixels.columnSpan(showing: ComponentDirection.red) == 0...389, "a bar, the screen's width")
        #expect(pixels.columnSpan(showing: ComponentDirection.blue) == nil, "never a card")
    }

    @Test("A jump names its target, never the item it goes to")
    func targets() {
        #expect(ConversationJump<Int>.newest.target == .newest)
        #expect(ConversationJump<Int>.unread.target == .unread)
        #expect(ConversationJump.item(7).target == .item)
    }

    @Test("The events write keeping to the newest at debug and each jump at info, under the template's category")
    func entries() {
        let log = ComponentLog()
        let events = ConversationTemplateEvents(log: log.log)
        events.keptToNewest(isOn: false)
        events.keptToNewest(isOn: true)
        events.jumped(target: .unread)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "keptToNewest isOn=false"),
            LogCoverageTests.Written(.debug, "keptToNewest isOn=true"),
            LogCoverageTests.Written(.info, "jumped target=unread")
        ])
        #expect(Set(log.sink.entries.map(\.category)) == [ConversationTemplateEvents.category])
    }

    @Test("The proxy's jumps write their target where there is somewhere to go, and nothing where there isn't")
    func proxyJumps() throws {
        let log = ComponentLog()
        let taps = ConversationTaps()
        let stage = Stage(
            ConversationTemplate(items: [1, 2, 3]) { item, proxy in
                Text(verbatim: "\(LogCoverageTests.appText) \(item)")
                    .onAppear { taps.proxy = proxy }
            }
            .frame(width: 390, height: 844)
            .log(log.log)
        )
        let proxy = try #require(taps.proxy)
        proxy.scrollToNewest()
        proxy.scrollToUnread()
        proxy.scroll(to: 2)
        proxy.scroll(to: 9)
        _ = stage
        #expect(log.written.filter { $0.message.hasPrefix("jumped") } == [
            LogCoverageTests.Written(.info, "jumped target=newest"),
            LogCoverageTests.Written(.info, "jumped target=item")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Drawn under a log, it writes its phase as every template does, and nothing of the app's words")
    func drawn() {
        let log = ComponentLog()
        func conversation(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                ConversationTemplate(items: [1, 2], phase: phase) { item, _ in
                    Text(verbatim: "\(LogCoverageTests.appText) \(item)")
                } banners: {
                    Text(verbatim: LogCoverageTests.appText)
                } composer: {
                    Text(verbatim: LogCoverageTests.appText)
                }
                .frame(width: 390, height: 844)
            }
            .log(log.log)
        }
        let stage = Stage(conversation(.loading))
        stage.show(conversation(.loaded))
        stage.show(conversation(.loaded, isShown: false))
        let written = log.sink.entries.filter { $0.category == ConversationTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loading"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=loaded"),
            LogCoverageTests.Written(.notice, "disappeared")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("The selection bar takes the composer's place while people select items")
    func selectionBarReplacesComposer() throws {
        func conversation(isSelecting: Bool) -> some View {
            ConversationTemplate(items: [1], isSelecting: isSelecting) { _, _ in
                Text(verbatim: "Hello")
            } composer: {
                ComponentDirection.probe(ComponentDirection.red)
            } selectionBar: {
                ComponentDirection.probe(ComponentDirection.blue)
            }
            .frame(width: 390, height: 844)
        }
        func shows(_ colour: SRGBColor, isSelecting: Bool) throws -> Bool {
            let centre = try ComponentDirection.centre(
                of: colour,
                in: conversation(isSelecting: isSelecting),
                family: .solid,
                direction: .leftToRight
            )
            return centre != nil
        }
        #expect(try shows(ComponentDirection.red, isSelecting: false))
        #expect(try !shows(ComponentDirection.blue, isSelecting: false))
        #expect(try !shows(ComponentDirection.red, isSelecting: true))
        #expect(try shows(ComponentDirection.blue, isSelecting: true))
    }

    @Test("At the newest the jump button stays hidden")
    func jumpHiddenAtNewest() throws {
        let conversation = ConversationTemplate(items: [1, 2]) { _, _ in
            Text(verbatim: "Hello")
        } jump: { _ in
            ComponentDirection.probe(ComponentDirection.red)
        }
        .frame(width: 390, height: 844)
        let centre = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: conversation,
            family: .solid,
            direction: .leftToRight
        )
        #expect(centre == nil)
    }

    @Test(
        "The items keep the app's direction: the template neither mirrors them nor pins them left to right",
        arguments: ComponentDirection.directions
    )
    func itemsKeepDirection(direction: LayoutDirection) throws {
        let conversation = ConversationTemplate(items: [1]) { _, _ in
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        }
        .frame(width: 390, height: 844)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: conversation,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its banners, items and composer draw inside the screen")
    func largestText() throws {
        let conversation = ConversationTemplate(items: [1, 2, 3]) { item, _ in
            Text(verbatim: "Running late, there by \(item)")
        } banners: {
            Text(verbatim: "Not in your contacts")
        } composer: {
            Text(verbatim: "Message")
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(
            conversation,
            width: 390,
            height: 844,
            family: .solid,
            direction: .leftToRight
        )
    }
}

/// Keeps the proxy a conversation hands its items, as an app's item would to jump to a quoted one.
@MainActor
private final class ConversationTaps {
    var proxy: ConversationProxy<Int>?
}

/// Counts how often a conversation asks for its jump button, which it does only while people are away from the newest.
@MainActor
private final class JumpAsks {
    private(set) var asked = 0

    /// Counts the ask, and returns a button that draws nothing.
    func ask(_ scroll: ConversationScrollToNewest) -> Color {
        asked += 1
        return .clear
    }
}

/// A banner that shows the style it's given: a red bar where it's drawn as a bar, a blue one as a card.
private struct BannerStyleProbe: View {
    @Environment(\.bannerStyle) private var style

    var body: some View {
        TemplateDrawing.bar(style == .bar ? ComponentDirection.red : ComponentDirection.blue, height: 40)
    }
}
