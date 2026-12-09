import CoreGraphics
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

struct ConcealedTests {
    @Test("Hidden content blurs in proportion to its longer side, and shown content doesn't blur")
    func blurFollowsSize() {
        let photo = CGSize(width: 240, height: 320)
        #expect(ConcealedLook.blurRadius(isConcealed: true, size: photo) == 320 * ConcealedLook.blurShare)
        #expect(ConcealedLook.blurRadius(isConcealed: false, size: photo) == 0)
    }

    /// A blur scaled by the shorter side left a phone number readable: a line of text is short and wide.
    @Test("A hidden line of text blurs further than it is tall, so its words can't be made out")
    func textLineUnreadable() {
        let line = CGSize(width: 180, height: 20)
        #expect(ConcealedLook.blurRadius(isConcealed: true, size: line) > line.height)
    }

    @Test("A view with no size, or one that isn't finite, doesn't blur", arguments: [
        CGSize.zero, CGSize(width: -10, height: -4), CGSize(width: CGFloat.infinity, height: 20)
    ])
    func degenerateSizes(size: CGSize) {
        #expect(ConcealedLook.blurRadius(isConcealed: true, size: size) == 0)
    }

    @Test("Hidden content is clipped to its bounds, and shown content to nothing")
    func clip() {
        let rect = CGRect(x: 0, y: 0, width: 300, height: 20)
        #expect(ConcealedClip(isConcealed: true).path(in: rect).boundingRect == rect)
        let shown = ConcealedClip(isConcealed: false).path(in: rect)
        #expect(shown.contains(CGPoint(x: -1_000, y: -1_000)))
        #expect(shown.contains(CGPoint(x: 10_000, y: 10_000)))
    }

    @Test("Each change between hidden and shown is written at debug, and an unchanged value writes nothing")
    func events() {
        let sink = InMemoryLogSink()
        let events = ConcealedEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        events.changed(from: true, to: false)
        events.changed(from: false, to: true)
        events.changed(from: true, to: true)
        #expect(sink.entries.map(\.category) == ["ui.concealed", "ui.concealed"])
        #expect(sink.entries.map(\.level) == [.debug, .debug])
        #expect(sink.entries.map(\.message) == [
            "concealment from=concealed to=shown",
            "concealment from=shown to=concealed"
        ])
    }
}

@MainActor
struct ConcealedAccessibilityTests {
    @Test("While hidden, VoiceOver skips the content, never reading what's hidden, and reads the cover's label")
    func concealed() {
        #expect(ConcealedLook.contentAccessibility(isConcealed: true).isHidden)
        let cover = ConcealedLook.coverAccessibility(label: Text(verbatim: "Visible once you accept"))
        #expect(cover.element == .ignoringParts)
        #expect(cover.label == .words(.given(Text(verbatim: "Visible once you accept"))))
        #expect(!cover.isHidden)
    }

    @Test("Once shown, VoiceOver reads the content as it is")
    func shown() {
        #expect(ConcealedLook.contentAccessibility(isConcealed: false) == ViewAccessibility())
    }
}
