import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The discovery template: when its stack counts as emptied, what it writes, the app's empty content in place of the
/// stack, the stack left in the direction the app's views take, and its layout at the largest text size.
@MainActor
struct DiscoveryTemplateTests {
    @Test("The stack is emptied when it goes from showing cards to having none, never when it had none to show")
    func emptied() {
        #expect(DiscoveryTemplateLook.emptied(from: .loaded, to: .empty))
        #expect(DiscoveryTemplateLook.emptied(from: .offline, to: .empty))
        #expect(!DiscoveryTemplateLook.emptied(from: .loading, to: .empty))
        #expect(!DiscoveryTemplateLook.emptied(from: .failed, to: .empty))
        #expect(!DiscoveryTemplateLook.emptied(from: .empty, to: .empty))
        #expect(!DiscoveryTemplateLook.emptied(from: .loaded, to: .failed))
    }

    @Test("The events write the stack emptied at notice, under the template's category")
    func entries() {
        let log = ComponentLog()
        DiscoveryTemplateEvents(log: log.log).stackEmptied()
        #expect(log.written == [LogCoverageTests.Written(.notice, "stackEmptied")])
        #expect(log.sink.entries.map(\.category) == [DiscoveryTemplateEvents.category])
    }

    @Test("Drawn under a log, it writes the stack emptied once people went through its cards, never the app's words")
    func drawnEmptied() {
        let log = ComponentLog()
        func discovery(_ phase: ContentPhase) -> some View {
            DiscoveryTemplate(phase: phase) {
                Text(verbatim: LogCoverageTests.appText)
            } empty: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 844)
            .log(log.log)
        }
        let stage = Stage(discovery(.loading))
        stage.show(discovery(.empty))
        stage.show(discovery(.loaded))
        stage.show(discovery(.empty))
        let messages = log.sink.entries.filter { $0.category == DiscoveryTemplateEvents.category }.map(\.message)
        #expect(messages.filter { $0 == "stackEmptied" }.count == 1, "\(messages)")
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("With nothing left, the app's empty content takes the stack's place")
    func emptyReplacesStack() throws {
        func discovery(_ phase: ContentPhase) -> some View {
            DiscoveryTemplate(phase: phase) {
                ComponentDirection.probe(ComponentDirection.red)
            } empty: {
                ComponentDirection.probe(ComponentDirection.blue)
            }
            .frame(width: 390, height: 844)
        }
        func shows(_ colour: SRGBColor, in phase: ContentPhase) throws -> Bool {
            let centre = try ComponentDirection.centre(
                of: colour,
                in: discovery(phase),
                family: .solid,
                direction: .leftToRight
            )
            return centre != nil
        }
        #expect(try shows(ComponentDirection.red, in: .loaded))
        #expect(try !shows(ComponentDirection.blue, in: .loaded))
        #expect(try !shows(ComponentDirection.red, in: .empty))
        #expect(try shows(ComponentDirection.blue, in: .empty))
    }

    @Test(
        "The stack keeps the app's direction: the template neither mirrors it nor pins it left to right",
        arguments: ComponentDirection.directions
    )
    func stackKeepsDirection(direction: LayoutDirection) throws {
        let discovery = DiscoveryTemplate {
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        } actions: {
            Text(verbatim: "Pass · Like")
        }
        .frame(width: 390, height: 844)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: discovery,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its header, stack and actions draw inside the screen")
    func largestText() throws {
        let discovery = DiscoveryTemplate {
            Text(verbatim: "Asha, 29 · Designer in Pune")
        } actions: {
            Text(verbatim: "Pass · Like")
        } header: {
            Text(verbatim: "Nearby · Ages 25 to 35")
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(discovery, width: 390, height: 844, family: .solid, direction: .leftToRight)
    }

    #if os(macOS)
    @Test(
        "At accessibility text sizes, with no cards to show, the header leads the placeholder or the app's content",
        arguments: [ContentPhase.loading, .empty, .failed]
    )
    func headerLeadsWithoutCards(phase: ContentPhase) throws {
        let discovery = DiscoveryTemplate(phase: phase) {
            Text(verbatim: "Card")
        } header: {
            TemplateDrawing.bar(ComponentDirection.blue)
        } empty: {
            TemplateDrawing.bar(ComponentDirection.red)
        } failure: {
            TemplateDrawing.bar(ComponentDirection.red)
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try TemplateDrawing.drawInWindow(discovery, size: CGSize(width: 390, height: 640))
        try TemplateDrawing.expectFiltersLead(pixels, in: phase)
    }

    @Test("At accessibility text sizes the header stays pinned over the cards, which don't scroll it")
    func headerPinsOverCards() throws {
        let discovery = DiscoveryTemplate {
            Color(ComponentDirection.red)
        } header: {
            TemplateDrawing.bar(ComponentDirection.blue)
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try TemplateDrawing.drawInWindow(discovery, size: CGSize(width: 390, height: 640))
        let header = try #require(pixels.rowSpan(showing: ComponentDirection.blue), "no header")
        let cards = try #require(pixels.rowSpan(showing: ComponentDirection.red), "no cards")
        #expect(header.upperBound < cards.lowerBound)
    }
    #endif
}
