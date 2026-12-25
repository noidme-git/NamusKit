import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The media-send template: what its proxy's send, remove and options write and do, that nothing is sent with no items,
/// what it writes as it shows, that a protected send hides the options, that the preview reaches the screen's edges,
/// and its bars in both directions and at the largest text size.
@MainActor
struct MediaSendTemplateTests {
    @Test("The events write each option toggled, item removed and send at info, by position and count")
    func entries() {
        let log = ComponentLog()
        let events = MediaSendTemplateEvents(log: log.log)
        events.optionToggled(index: 1, isOn: false)
        events.itemRemoved(index: 2)
        events.sendTapped(count: 4)
        #expect(log.written == [
            Written(.info, "optionToggled index=1 isOn=false"),
            Written(.info, "itemRemoved index=2"),
            Written(.info, "sendTapped count=4")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == MediaSendTemplateEvents.category })
    }

    @Test("Through its proxy, remove writes which item and runs the app's remove; send writes how many go and sends")
    func proxySendsAndRemoves() throws {
        let log = ComponentLog()
        let kept = KeptMediaSendProxy()
        let removed = HeldValue<[Int]>([])
        let sends = HeldValue(0)
        // Held to the end: a view let go of disappears, and writes so.
        let stage = Stage(
            MediaSendTemplate(itemCount: 3) {
                Color.clear
            } caption: { mediaSend in
                kept.keep(mediaSend)
            } remove: { index in
                removed.value.append(index)
            } send: {
                sends.value += 1
            }
            .frame(width: 390, height: 640)
            .log(log.log)
        )
        let mediaSend = try #require(kept.proxy)
        #expect(mediaSend.itemCount == 3)
        mediaSend.remove(at: 1)
        mediaSend.send()
        #expect(removed.value == [1])
        #expect(sends.value == 1)
        let written = log.sink.entries.filter { $0.category == MediaSendTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.info, "itemRemoved index=1"),
            Written(.info, "sendTapped count=3")
        ])
        withExtendedLifetime(stage) {}
    }

    @Test("With no items, as after people remove the last, its proxy sends nothing and writes nothing")
    func nothingToSend() throws {
        let log = ComponentLog()
        let kept = KeptMediaSendProxy()
        let sends = HeldValue(0)
        // Held to the end: a view let go of disappears, and writes so.
        let stage = Stage(
            MediaSendTemplate(itemCount: 0) {
                Color.clear
            } caption: { mediaSend in
                kept.keep(mediaSend)
            } send: {
                sends.value += 1
            }
            .frame(width: 390, height: 640)
            .log(log.log)
        )
        try #require(kept.proxy).send()
        #expect(sends.value == 0)
        let written = log.sink.entries.filter { $0.category == MediaSendTemplateEvents.category }
        #expect(written.map(Written.init) == [Written(.notice, "appeared phase=loaded")])
        withExtendedLifetime(stage) {}
    }

    @Test("Send is drawn on the accent while there are items, and waits, without it, while there are none")
    func sendWaitsWithNoItems() throws {
        func mediaSend(itemCount: Int) -> some View {
            MediaSendTemplate(itemCount: itemCount) {
                Color.clear
            } caption: { _ in
                Text(verbatim: "Add a caption")
            } send: {}
            .frame(width: 390, height: 640)
        }
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let accent = try #require(ButtonColors.colors(.prominent, tone: .accent, isEnabled: true, in: palette).fill)
        func sendShows(itemCount: Int) throws -> Bool {
            try ComponentDirection.centre(
                of: accent,
                in: mediaSend(itemCount: itemCount),
                family: .solid,
                direction: .leftToRight
            ) != nil
        }
        #expect(try sendShows(itemCount: 1))
        #expect(try !sendShows(itemCount: 0))
    }

    @Test("An option's binding passes each change to the app, written by the option's position; no change, nothing")
    func optionsAreWritten() {
        let log = ComponentLog()
        let viewOnce = HeldValue(false)
        let highQuality = HeldValue(true)
        let mediaSend = MediaSendProxy(
            itemCount: 1,
            events: MediaSendTemplateEvents(log: log.log),
            remove: { _ in },
            send: {}
        )
        mediaSend.option(0, isOn: viewOnce.binding).wrappedValue = true
        mediaSend.option(0, isOn: viewOnce.binding).wrappedValue = true
        mediaSend.option(1, isOn: highQuality.binding).wrappedValue = false
        #expect(viewOnce.value)
        #expect(!highQuality.value)
        #expect(log.written == [
            Written(.info, "optionToggled index=0 isOn=true"),
            Written(.info, "optionToggled index=1 isOn=false")
        ])
    }

    @Test("Drawn under a log, it writes that it shows and goes, never the app's words")
    func drawn() {
        let log = ComponentLog()
        func mediaSend(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                MediaSendTemplate(itemCount: 2) {
                    Text(verbatim: Written.appText)
                } tools: {
                    Text(verbatim: Written.appText)
                } caption: { _ in
                    Text(verbatim: Written.appText)
                } recipients: {
                    Text(verbatim: Written.appText)
                } send: {}
                .frame(width: 390, height: 640)
            }
            .log(log.log)
        }
        let stage = Stage(mediaSend(isShown: true))
        stage.show(mediaSend(isShown: false))
        let written = log.sink.entries.filter { $0.category == MediaSendTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(Written.appText) })
    }

    @Test("A protected send hides the app's options; any other shows them", arguments: [false, true])
    func protectedHidesOptions(isProtected: Bool) throws {
        let mediaSend = MediaSendTemplate(itemCount: 1, isProtected: isProtected) {
            Color.clear
        } options: { _ in
            ComponentDirection.probe(ComponentDirection.red)
        } caption: { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        } send: {}
        .frame(width: 390, height: 640)
        let options = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: mediaSend,
            family: .solid,
            direction: .leftToRight
        )
        let caption = try ComponentDirection.centre(
            of: ComponentDirection.blue,
            in: mediaSend,
            family: .solid,
            direction: .leftToRight
        )
        #expect((options != nil) == !isProtected)
        #expect(caption != nil)
    }

    @Test("The app's preview reaches the screen's edges, under the bars", arguments: ComponentDirection.directions)
    func previewIsFullBleed(direction: LayoutDirection) throws {
        let mediaSend = MediaSendTemplate(itemCount: 1) {
            Color(ComponentDirection.red)
        } caption: { _ in
            Text(verbatim: "Add a caption")
        } send: {}
        let pixels = try ComponentDirection.draw(
            mediaSend.frame(width: 390, height: 640),
            in: .solid,
            direction: direction
        )
        // The drawing is padded by 8 points, at two pixels a point: the screen's edges are 16 pixels in.
        let middle = 16 + 640
        #expect(pixels.colour(column: 16, row: middle).colour == ComponentDirection.red)
        #expect(pixels.colour(column: 16 + 2 * 390 - 1, row: middle).colour == ComponentDirection.red)
    }

    @Test(
        "Tools lead and options trail: on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func toolsLead(direction: LayoutDirection) throws {
        let mediaSend = MediaSendTemplate(itemCount: 1) {
            Color.clear
        } tools: {
            ComponentDirection.probe(ComponentDirection.red)
        } options: { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        } send: {}
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: mediaSend,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its bars stay inside the screen")
    func largestText() throws {
        let mediaSend = MediaSendTemplate(itemCount: 3) {
            Color.clear
        } tools: {
            Text(verbatim: "Crop · Draw · Text")
        } options: { _ in
            Text(verbatim: "View once")
        } thumbnails: { _ in
            Text(verbatim: "1 · 2 · 3")
        } caption: { _ in
            Text(verbatim: "Add a caption")
        } recipients: {
            Text(verbatim: "To Asha Rao and 2 others")
        } send: {}
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(mediaSend, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }
}

/// The proxy a test's media-send screen gave its caption.
@MainActor
final class KeptMediaSendProxy {
    /// The proxy the caption was last given.
    var proxy: MediaSendProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: MediaSendProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}
