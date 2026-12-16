import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct NotificationRowTests {
    typealias Written = LogCoverageTests.Written

    static let date = Date(timeIntervalSince1970: 1_796_000_000)

    static func row(
        isUnread: Bool = true,
        onOpen: @escaping () -> Void = {},
        onDelete: (() -> Void)? = nil
    ) -> some View {
        NotificationRow(Text(verbatim: "Meera replied to your comment"), id: "n1", date: date, isUnread: isUnread) {
            Avatar("Meera")
        } onOpen: {
            onOpen()
        } onDelete: {
            onDelete?()
        }
        .frame(width: 360)
    }

    @Test("A tap opens what it's about, and deleting removes it: each written at info, its identifier redacted")
    func openAndDelete() {
        let log = ComponentLog()
        let events = NotificationRowEvents(log: log.log)
        var opened = 0
        var deleted = 0
        NotificationRowLook.open("n1", events: events) { opened += 1 }
        NotificationRowLook.delete("n1", events: events) { deleted += 1 }
        #expect(opened == 1)
        #expect(deleted == 1)
        #expect(log.written == [Written(.info, "opened id=<redacted>"), Written(.info, "deleted id=<redacted>")])
        #expect(!log.written.contains { $0.message.contains("n1") })
    }

    @Test("VoiceOver reads one button, Unread first while it is, with Delete among its actions where it can be deleted")
    func words() {
        let marker = NotificationRowLook.unreadAccessibility
        #expect(AccessibilityWords(marker).label == "Unread")
        #expect(marker.element == .ignoringParts)
        #expect(marker.sortPriority == 1, "read before the sentence in the row's one element")
        let deletable = NotificationRowLook.accessibility(canDelete: true)
        #expect(AccessibilityWords(deletable).actionNames == ["Delete"])
        #expect(NotificationRowLook.accessibility(canDelete: false).actions.isEmpty)
        let unread = AppliedAccessibilityReading.values(in: Self.row(isUnread: true))
        #expect(unread.contains(marker))
        #expect(unread.contains(NotificationRowLook.leadingAccessibility), "the sentence names who or what it's about")
        let read = AppliedAccessibilityReading.values(in: Self.row(isUnread: false))
        #expect(!read.contains(marker))
    }

    @Test("VoiceOver's Delete action deletes it, as a swipe does in a list")
    func deleteAction() throws {
        var deleted = false
        let drawn = DrawnAccessibility(Self.row(onDelete: { deleted = true }))
        try drawn.performAction(named: "Delete")
        #expect(deleted)
        let confirmed = Text(verbatim: "Your booking for Saturday is confirmed")
        let fixed = NotificationRow(confirmed, id: "n2", date: Self.date, isUnread: false) {
            EmptyView()
        } onOpen: {}
        #expect(throws: DrawnAccessibility.Missing.self) {
            try DrawnAccessibility(fixed).performAction(named: "Delete")
        }
    }

    /// A thumbnail that failed to load was a Try Again button inside the row's button: a tap on it loaded it again
    /// instead of opening the entry, and VoiceOver, reading the row as one element, couldn't reach it.
    @Test("A thumbnail that fails to load shows its placeholder, and the row offers Try Again, which loads it again")
    func failedThumbnail() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        let photo = ImageReference(id: "photo-1", accessibilityLabel: Text(verbatim: "Your photo"))
        var opened = 0
        let row = NotificationRow(
            Text(verbatim: "Meera liked your photo"),
            id: "n3",
            date: Self.date,
            isUnread: false,
            thumbnail: photo
        ) {
            Avatar("Meera")
        } onOpen: {
            opened += 1
        }
        let drawn = DrawnAccessibility(row.frame(width: 360).imageLoader(loader).log(log.log))
        let failed = NotificationRowLook.accessibility(
            canDelete: false,
            thumbnail: LoadedImageReading(.failed, of: photo, hasLoader: true)
        )
        // The load runs in the thumbnail's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the row reads the thumbnail that failed")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "no button of the thumbnail's own inside")
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the thumbnail again")
        #expect(log.written.filter { $0.level == .info } == [Written(.info, "retryTapped")])
        #expect(opened == 0)
        // Loaded, the row offers nothing more.
        let loaded = NotificationRowLook.accessibility(
            canDelete: true,
            thumbnail: LoadedImageReading(.loaded, of: photo, hasLoader: true)
        )
        #expect(AccessibilityWords(loaded).actionNames == ["Delete"])
    }

    /// A row reads the first loaded image drawn in it: heard at the row's button, a picture of the app's own at the
    /// leading edge, drawn first, decided whether the row offered to load its thumbnail again.
    @Test("Only the thumbnail's own load decides the row's Try Again, never a picture of the app's at the leading edge")
    func leadingPictureFails() async {
        let photo = ImageReference(id: "photo-1", accessibilityLabel: Text(verbatim: "Your photo"))
        let face = ImageReference(id: "face-1", accessibilityLabel: Text(verbatim: "Meera"))
        let row = NotificationRow(
            Text(verbatim: "Meera liked your photo"),
            id: "n4",
            date: Self.date,
            isUnread: false,
            thumbnail: photo
        ) {
            LoadedImage(face)
                .frame(width: 40, height: 40)
        } onOpen: {}
        let drawn = DrawnAccessibility(row.frame(width: 360).imageLoader(FailsOne(face.id)))
        // Both loads run in their pictures' tasks, which a yield lets finish; the next drawing shows how they ended:
        // the face's own button that tries again, and the thumbnail's picture. A row reads the same while its
        // thumbnail loads as once it has, so it waits for both.
        let thumbnailShown = LoadedImageLook.imageAccessibility(label: photo.accessibilityLabel)
        func settled() -> Bool {
            drawn.applied.contains(LoadedImageLook.retryAccessibility) && drawn.applied.contains(thumbnailShown)
        }
        for _ in 0..<20 where !settled() {
            await Task.yield()
            drawn.redraw()
        }
        #expect(settled(), "the face failed to load and the thumbnail loaded")
        // The row hears its thumbnail's stage as it's drawn, and reads it in the drawing after.
        for _ in 0..<2 {
            await Task.yield()
            drawn.redraw()
        }
        let failed = NotificationRowLook.accessibility(
            canDelete: false,
            thumbnail: LoadedImageReading(.failed, of: photo, hasLoader: true)
        )
        #expect(!drawn.applied.contains(failed), "the picture that failed isn't the thumbnail")
    }

    @Test(
        "Who or what it's about comes first, then the sentence, from the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let sentence = ComponentDirection.probe(ComponentDirection.blue)
        let row = NotificationRow(sentence, id: "n1", date: Self.date, isUnread: true) {
            ComponentDirection.probe(ComponentDirection.red)
        } onOpen: {}
        .frame(width: 360)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: row,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(row, width: 360, height: 120, family: family, direction: direction)
    }

    @Test(
        "Its sentence in each script shows whole, wrapping at the largest sizes, with a thumbnail beside or under it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { sentence in
            NotificationRow(sentence, id: "n1", date: Self.date, isUnread: true, thumbnail: ImageReference(id: "p")) {
                Avatar("Meera")
            } onOpen: {}
        }
    }

    @Test("A thumbnail sits beside the sentence, and under it where the theme stacks content at large text sizes")
    func thumbnailPlace() {
        let regular = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(!NotificationRowLook.stacksThumbnail(in: regular))
        var large = AccessibilityPreferences.standard
        large.dynamicTypeSize = .accessibility3
        #expect(NotificationRowLook.stacksThumbnail(in: ResolvedTheme(theme: .solid, settings: large)))
    }

    @Test("Its spacing and its thumbnail's side come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = NotificationRowMetrics(NotificationRowTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.thumbnailSide == theme.sizes.controlSide(.extraLarge))
        let custom = NotificationRowMetrics(NotificationRowTokens(spacing: 4, thumbnailSide: 56), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSide == TokenSafety.length((56 * theme.density.scale).rounded()))
    }
}

/// A loader that fails to load one picture, and hands back a symbol for every other.
private final class FailsOne: ImageLoader {
    /// The identifier of the picture it fails to load.
    let failing: String

    init(_ failing: String) {
        self.failing = failing
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        guard reference.id != failing else { throw FakeLoadFailure.offline }
        return Image(systemName: "photo")
    }
}
