#if os(macOS)
import AppKit
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The paged feed in a window, where its scroll view pages: the page on screen is the one its fixed pause and mute act
/// on, and the one it writes, whatever position binding the app passes, even one it never follows. The fixed pause is
/// pressed as VoiceOver and Voice Control activate it, through the action it gives them.
extension PagedFeedTemplateTests {
    @Test("Paged to its second page under a position the app doesn't follow, it writes that page and pauses its video")
    func controlsFollowThePageOnScreen() throws {
        let log = ComponentLog()
        let plays = PagePlays()
        let controls = Activations()
        let feed = PagedFeedTemplate(
            [10, 11, 12].map(PagedClip.init),
            position: .constant(nil)
        ) { clip in
            Text(verbatim: "Clip \(clip.id)")
        } page: { clip, mayPlay, _ in
            plays.record(clip.id, mayPlay: mayPlay)
        } overlay: { _ in
            EmptyView()
        }
        .environment(\.autoplayDeviceSettings, .fixed(allowing: true))
        .frame(width: 390, height: 844)
        .theme(.solid)
        .allowingMotion()
        .log(log.log)
        .overlayPreferenceValue(AppliedAccessibilityActions.self) { performers in
            controls.record(performers)
        }
        let host = NSHostingView(rootView: feed)
        let window = WindowedView(host: host, size: CGSize(width: 390, height: 844))
        defer { window.close() }
        let scrollView = try #require(host.firstScrollView)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 844))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let second = Written(.debug, "page index=1")
        window.settle { log.written.contains(second) && plays.latest[11] == true }
        #expect(log.written.contains(second))
        #expect(plays.latest[11] == true, "the second page's video plays by itself, as autoplay lets it")
        try controls.activate(named: "Pause")
        window.settle { plays.latest[11] == false }
        #expect(plays.latest[11] == false, "the fixed button paused the page on screen")
        #expect(plays.latest[10] != true, "and played no other")
    }
}

/// An item of a paged feed: a clip, by its number.
private struct PagedClip: Identifiable {
    let id: Int
}

/// The elements a drawn view last offered VoiceOver with actions of their own.
@MainActor
private final class Activations {
    private var performers: [AppliedAccessibilityActions.Performer] = []

    /// Keeps `performers`, as the view last offered them, and draws nothing.
    func record(_ performers: [AppliedAccessibilityActions.Performer]) -> Color {
        self.performers = performers
        return Color.clear
    }

    /// Activates the first element read by `name`, in English, that runs an action of its own, as a double tap does.
    func activate(named name: String) throws {
        let performer = try #require(performers.first {
            $0.accessibility.activation != nil && $0.accessibility.label.words?.spokenEnglish == name
        })
        performer.perform(try #require(performer.accessibility.activation))
    }
}

/// Whether each page of a feed was last told its video may play.
@MainActor
private final class PagePlays {
    private(set) var latest: [Int: Bool] = [:]

    /// Records what the page `id` was told, and draws it.
    func record(_ id: Int, mayPlay: Bool) -> some View {
        latest[id] = mayPlay
        return Color.gray
    }
}

extension NSView {
    /// The first scroll view in this view's tree, nearest first.
    var firstScrollView: NSScrollView? {
        scrollViews.first
    }

    /// Every scroll view in this view's tree, nearest first: a screen's own before one nested in its content.
    var scrollViews: [NSScrollView] {
        var found: [NSScrollView] = []
        var views: [NSView] = [self]
        while !views.isEmpty {
            let view = views.removeFirst()
            if let scrollView = view as? NSScrollView {
                found.append(scrollView)
            }
            views += view.subviews
        }
        return found
    }
}
#endif
