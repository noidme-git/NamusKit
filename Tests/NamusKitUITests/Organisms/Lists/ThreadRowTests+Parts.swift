import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A conversation row's parts: its picture, which keeps its photo and shows a presence only for one person, and its
/// last item, read as one part.
extension ThreadRowTests {
    @Test("A group's picture never reads or shows Online, a member composing included; a person's does")
    func groupPresence() {
        var group = Self.quiet
        group.presence = .composing(.text)
        let applied = AppliedAccessibilityReading.values(in: Self.row(group))
        #expect(applied.contains(DecoratedAvatarLook.accessibility(presence: .hidden, ring: nil)))
        #expect(!applied.contains(DecoratedAvatarLook.accessibility(presence: .composing(.text), ring: nil)))
        var person = Self.unread
        person.presence = .composing(.text)
        let online = DecoratedAvatarLook.accessibility(presence: .composing(.text), ring: nil)
        #expect(AppliedAccessibilityReading.values(in: Self.row(person)).contains(online))
        #expect(AccessibilityWords(online).value == "Online")
    }

    /// A last item's kind showed only as an unnamed symbol beside its words, and its delivery mark was read before
    /// them: VoiceOver heard "Read, You: At the beach" for a photo with a caption.
    @Test("VoiceOver reads the last item's line as one part: who wrote it, what kind it is, its words, then its mark")
    func itemReading() throws {
        func reading(_ item: ThreadSummary.LastItem) -> String? {
            AccessibilityWords(ThreadRowLook.itemAccessibility(item)).label
        }
        let beach = Text(verbatim: "At the beach")
        let you = Text(verbatim: "You")
        #expect(reading(.init(kind: .photo, excerpt: beach, author: you, date: Self.date, status: .read))
            == "You: Photo, At the beach, Read")
        let sent = ThreadSummary.LastItem(kind: .photo, author: you, date: Self.date, status: .delivered)
        #expect(reading(sent) == "You: Photo, Delivered")
        #expect(reading(.init(kind: .voice(.seconds(42)), date: Self.date)) == "Voice message, 42 seconds")
        #expect(reading(.init(excerpt: Text(verbatim: "See you at 5"), date: Self.date)) == "See you at 5")
        let item = ThreadSummary.LastItem(kind: .location, excerpt: Text(verbatim: "Home"), date: Self.date)
        var thread = Self.unread
        thread.lastItem = item
        let applied = AppliedAccessibilityReading.values(in: Self.row(thread))
        #expect(applied.contains(ThreadRowLook.itemAccessibility(item)))
        #expect(ThreadRowLook.itemAccessibility(item).element == .ignoringParts, "its symbol and words, read once")
    }

    /// The row dropped its menu once no action applied, which made it another view: its picture lost the photo it
    /// had and loaded it again.
    @Test("Its picture keeps its photo as the row's last action stops applying: the row stays the same view")
    func keepsItsPhoto() async throws {
        let loader = FakeImageLoader(.image)
        func drawn(_ thread: ThreadSummary) -> some View {
            ThreadRow(thread, actions: [.markRead]) {} perform: { _ in }
                .frame(width: 360)
                .imageLoader(loader)
        }
        var thread = Self.unread
        thread.image = ImageReference(id: "asha-photo")
        let stage = Stage(drawn(thread))
        for _ in 0..<20 where loader.pixelSizes.isEmpty {
            await Task.yield()
            stage.show(drawn(thread))
        }
        try #require(loader.pixelSizes.count == 1)
        // Read now: Mark as Read no longer applies, and the row offers nothing.
        thread.unreadCount = 0
        #expect(ThreadRowLook.placement([.markRead], for: thread).menu.isEmpty)
        for _ in 0..<20 {
            await Task.yield()
            stage.show(drawn(thread))
        }
        #expect(loader.pixelSizes.count == 1, "the photo it had wasn't loaded again")
        // The same wait sees a load the row does start: a new photo's.
        thread.image = ImageReference(id: "asha-new-photo")
        for _ in 0..<20 where loader.pixelSizes.count == 1 {
            await Task.yield()
            stage.show(drawn(thread))
        }
        #expect(loader.pixelSizes.count == 2)
    }
}
