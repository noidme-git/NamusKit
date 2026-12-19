import SwiftUI

/// What the frame reads to VoiceOver, its words, and where it draws a template's top bar.
enum TemplateFrameLook {
    /// Where the frame draws a template's top bar.
    enum TopBarPlace: Equatable {
        /// Pinned above the content, on the theme's bar surface.
        case pinned
        /// At the top of the template's content, which draws it there, scrolling with it: the frame draws none.
        case content
        /// At the top of the frame's own column, scrolling, above the placeholders or the app's empty or failure
        /// content.
        case column
    }

    /// The frame: a container of the template's parts, so VoiceOver reads them in order and can skip past them.
    static let frame = ViewAccessibility(element: .container)

    /// Where the frame draws a template's top bar in `phase`, laid out in `arrangement`: pinned where the arrangement
    /// pins it. Where it doesn't, at accessibility text sizes: while the template's content shows, loaded or offline,
    /// at its top where the bar `scrollsWithContent`, and pinned where it doesn't, as over a deck of cards; while none
    /// shows, loading, empty or failed, at the top of the frame's own column, so it never covers what shows there.
    static func topBarPlace(
        in phase: ContentPhase,
        arrangement: TemplateArrangement,
        scrollsWithContent: Bool
    ) -> TopBarPlace {
        guard !arrangement.pinsTopBar else { return .pinned }
        return switch phase {
        case .loaded, .offline: scrollsWithContent ? .content : .pinned
        case .loading, .empty, .failed: .column
        }
    }

    /// A column: a container, so VoiceOver reads one column through before the next.
    static let column = ViewAccessibility(element: .container)

    /// "You're offline": the offline bar's title.
    static var offlineTitle: LocalizedStringResource {
        LocalizedStringResource(
            "template-frame.offline",
            defaultValue: "You're offline",
            bundle: #bundle,
            comment: """
                The title of a bar at the top of a screen while the phone has no connection: the screen still shows \
                what it last loaded.
                """
        )
    }

    /// "Updated 5 min. ago": how long ago the content an offline screen shows was updated, written as a relative
    /// timestamp at `moment`.
    static func updated(at moment: TimestampMoment) -> Text {
        let relative = TimestampFormat.words(.relative, at: moment).text(in: moment.locale)
        return Text(
            "template-frame.updated \(relative)",
            bundle: #bundle,
            comment: """
                Under the title of a bar saying the phone is offline: how long ago the screen's content was last \
                updated, such as Updated 5 min. ago.
                """
        )
    }
}
