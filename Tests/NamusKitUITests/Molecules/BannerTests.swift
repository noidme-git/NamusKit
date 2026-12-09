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

    @Test("A banner's summary has its tone and which parts it has")
    func summary() {
        let full = Banner("Offline", message: Text("Retrying"), tone: .warning, isPresented: .constant(true)) {
            Button("Settings") {}
        }
        #expect(full.summary == BannerSummary(tone: .warning, hasMessage: true, hasActions: true, isClosable: true))
        let plain = Banner("Saved", tone: .success)
        #expect(plain.summary == BannerSummary(tone: .success, hasMessage: false, hasActions: false, isClosable: false))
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
}
