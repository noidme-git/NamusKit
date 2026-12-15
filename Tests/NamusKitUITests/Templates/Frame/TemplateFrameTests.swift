import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What every template shares through the frame: the phase and what the log may say of it, the arrangement each width
/// and text size gives, the requests for more, the shared entries, the offline bar, and what VoiceOver gets.
@MainActor
struct TemplateFrameTests {
    @Test("A phase's kind leaves out an offline phase's date, and only loaded and offline show the app's content")
    func phaseKinds() {
        let phases: [ContentPhase] = [.loading, .loaded, .empty, .failed, .offline(lastUpdated: nil)]
        #expect(phases.map(\.kind) == [.loading, .loaded, .empty, .failed, .offline])
        #expect(ContentPhase.offline(lastUpdated: Date(timeIntervalSince1970: 1_000)).kind == .offline)
        #expect(phases.map(\.showsContent) == [false, true, false, false, true])
        #expect(ContentPhase.offline(lastUpdated: nil) != .offline(lastUpdated: Date(timeIntervalSince1970: 0)))
    }

    @Test("A phone held upright lays out one column at the compact margins, and a grid of two")
    func compact() {
        let arrangement = Self.arrangement(width: 390, sizeClass: .compact)
        #expect(arrangement.widthClass == .compact)
        #expect(arrangement.margin == 16)
        #expect(arrangement.gutter == 12)
        #expect(!arrangement.showsSideColumn)
        #expect(arrangement.mainColumnWidth == 390)
        #expect(arrangement.gridColumns == 2)
        #expect(arrangement.readableInset(in: 390) == 16)
    }

    @Test("A wide screen puts the side column beside the main one, whose words keep the readable width in the middle")
    func regular() {
        let arrangement = Self.arrangement(width: 1_180, sizeClass: .regular)
        #expect(arrangement.widthClass == .regular)
        #expect(arrangement.margin == 24)
        #expect(arrangement.showsSideColumn)
        #expect(arrangement.sideColumnWidth == 320)
        // 1,180 less the 320-point side column and the 24-point margin beyond it.
        #expect(arrangement.mainColumnWidth == 836)
        #expect(arrangement.readableInset(in: arrangement.mainColumnWidth) == 82)
        #expect(arrangement.gridColumns == 5)
        // A template with nothing for a side column keeps the whole width, its words still at the readable width.
        let alone = Self.arrangement(width: 1_180, sizeClass: .regular, hasSideColumn: false)
        #expect(!alone.showsSideColumn)
        #expect(alone.mainColumnWidth == 1_180)
        #expect(alone.readableInset(in: 1_180) == 254)
    }

    @Test("At accessibility text sizes everything lays out in one column, a grid's too, at any width")
    func stacked() {
        let arrangement = Self.arrangement(width: 1_180, sizeClass: .regular, stacksContent: true)
        #expect(!arrangement.showsSideColumn)
        #expect(arrangement.mainColumnWidth == 1_180)
        #expect(arrangement.gridColumns == 1)
    }

    @Test("A side column shows only where the main column keeps its least width, never where the system says compact")
    func sideColumnRoom() {
        var layout = Theme.Layout.standard
        layout.sideColumnWidth = 420
        // 700 - 48 - 16 - 420 = 216 fits a 180-point column; 640 leaves 156, which doesn't.
        #expect(Self.arrangement(width: 700, sizeClass: nil, layout: layout).showsSideColumn)
        #expect(!Self.arrangement(width: 640, sizeClass: nil, layout: layout).showsSideColumn)
        #expect(!Self.arrangement(width: 852, sizeClass: .compact).showsSideColumn)
    }

    @Test("A template asks for more once at each count of items it reaches, numbering its requests from 1")
    func paging() {
        var paging = TemplatePaging()
        #expect(paging.request(at: 20) == 1)
        #expect(paging.request(at: 20) == nil)
        #expect(paging.request(at: 40) == 2)
        #expect(paging.request(at: 40) == nil)
        #expect(paging.request(at: 20) == 3)
        #expect(paging.requests == 3)
    }

    @Test("The offline bar's words are the kit's, keyed to the frame")
    func offlineWords() {
        #expect(TemplateFrameLook.offlineTitle.key == "template-frame.offline")
        #expect(String(localized: TemplateFrameLook.offlineTitle.withLocale("en")) == "You're offline")
    }

    /// The arrangement at `width` with the standard layout, unless given another.
    private static func arrangement(
        width: CGFloat,
        sizeClass: UserInterfaceSizeClass?,
        layout: Theme.Layout = .standard,
        stacksContent: Bool = false,
        hasSideColumn: Bool = true
    ) -> TemplateArrangement {
        TemplateArrangement(
            width: width,
            sizeClass: sizeClass,
            layout: layout,
            stacksContent: stacksContent,
            hasSideColumn: hasSideColumn
        )
    }
}

extension LocalizedStringResource {
    /// This resource in the locale `identifier`.
    fileprivate func withLocale(_ identifier: String) -> LocalizedStringResource {
        var resource = self
        resource.locale = Locale(identifier: identifier)
        return resource
    }
}
