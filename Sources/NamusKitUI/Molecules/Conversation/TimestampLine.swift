import SwiftUI

/// The time and status at the corner of an item: "14:05" and its delivery mark at a bubble's corner, in a list's
/// preview, or over a photo, with the marks an item carries, such as starred, pinned or edited.
///
/// ```swift
/// TimestampLine(message.date, status: .read, flags: [.edited, .starred])
/// TimestampLine(photo.date, status: .delivered, onMedia: true)   // over a photo, on a shade
/// TimestampLine(message.date)                                     // someone else's message: no status
/// ```
///
/// - States: a time alone, or with a ``DeliveryStatus`` for what the person sent; ``Flags`` for an item that's
///   protected, disappearing, pinned or starred, each a symbol, or edited, in words. Over media it sits on the
///   theme's surface over media, and every part takes that surface's colour.
/// - Layout: the flags, "Edited", the time and the delivery mark, in that order from the leading edge, so the mark
///   sits at the trailing corner in either direction; the words wrap rather than being cut short at the largest text
///   sizes. Put it after a message's last line, or under it where it won't fit: the bubble around it decides.
///
/// VoiceOver reads it as one element joining its parts: each flag by its name ("Starred"), "Edited", the time in full
/// and the status ("Read"), so a bubble that combines its own words with it reads "…, Friday, 4 December 2026 at 2:05
/// PM, Read". It writes nothing to the log: it has no control, and the code that changes an item writes it.
///
/// Don't show a status on what someone else sent: only the person's own items have one. Don't use it for a relative
/// time in a list ("2 hr. ago"); that's ``TimestampText``.
///
/// - Made of: an ``Icon`` for each flag, the words "Edited" in a text role, a ``TimestampText`` in its time style and a
///   ``DeliveryMark``, on the theme's surface over media when it's over a photo, with ``TextMarkRoom`` above and below
///   its words on a bubble.
/// - Used by: ``Bubble``, ``MediaThumbnail``, ``MediaViewer``, and an app's media and list previews; the message
///   organisms.
public struct TimestampLine: View {
    /// The marks an item carries beside its time.
    public struct Flags: OptionSet, Sendable, Hashable {
        /// The flags' bits.
        public let rawValue: Int

        /// Creates flags from their bits.
        ///
        /// - Parameter rawValue: The bits, one for each flag.
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// The item was changed after it was sent: "Edited", in words.
        public static let edited = Flags(rawValue: 1 << 0)
        /// The person starred the item: a star.
        public static let starred = Flags(rawValue: 1 << 1)
        /// The item is pinned: a pin.
        public static let pinned = Flags(rawValue: 1 << 2)
        /// The item disappears after a while: a timer.
        public static let disappearing = Flags(rawValue: 1 << 3)
        /// The item is protected, such as one that can be seen only once or kept from forwarding: a lock.
        public static let protected = Flags(rawValue: 1 << 4)
    }

    private let date: Date
    private let status: DeliveryStatus?
    private let flags: Flags
    /// Whether the line sits over a photo or a video, on the theme's surface over media.
    let isOnMedia: Bool

    /// Creates a timestamp line.
    ///
    /// - Parameters:
    ///   - date: When the item was sent.
    ///   - status: How far it has got, for what the person sent; nil, the default, for anyone else's.
    ///   - flags: The marks it carries; none by default.
    ///   - onMedia: Whether the line sits over a photo or a video, on the theme's surface over media; false by default.
    public init(_ date: Date, status: DeliveryStatus? = nil, flags: Flags = [], onMedia: Bool = false) {
        self.date = date
        self.status = status
        self.flags = flags
        isOnMedia = onMedia
    }

    @Environment(\.resolvedTheme) private var theme

    /// The line.
    public var body: some View {
        let tokens = theme.components.timestampLine
        let look = TimestampLineLook(textRole: tokens.resolvedTextRole, isOnMedia: isOnMedia)
        HStack(alignment: .firstTextBaseline, spacing: tokens.spacing(in: theme)) {
            ForEach(TimestampLineLook.symbols(for: flags), id: \.systemImage) { flag in
                Icon(Text(flag.name), systemImage: flag.systemImage, coloring: look.symbolColoring)
            }
            if flags.contains(.edited) {
                Text(TimestampLineLook.edited)
            }
            TimestampText(date, style: .time)
            if let status {
                DeliveryMark(status, onMedia: isOnMedia)
            }
        }
        .textLook(look.text)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(TimestampLineShade(isShown: isOnMedia))
        .viewAccessibility(TimestampLineLook.accessibility)
    }
}

/// What a timestamp line draws and what VoiceOver hears of it: pure value code, which writes nothing to the log.
struct TimestampLineLook: Equatable {
    /// One flag's symbol and the name VoiceOver reads for it.
    struct Symbol: Equatable {
        /// The flag's SF Symbol.
        let systemImage: String
        /// Its name.
        let name: LocalizedStringResource
    }

    /// The words and symbols' look: the role's caption type, in its quieter colour on a bubble, or the surface's colour
    /// over media.
    let text: TextLook
    /// The flags' colour: the palette's colour for marks, or the surface's over media.
    let symbolColoring: Icon.Coloring

    /// The look of a line in `textRole`, over media or not.
    init(textRole: TextRole, isOnMedia: Bool) {
        text = TextLook(
            textRole,
            textStyle: .caption2,
            usesMonospacedDigits: true,
            coloring: isOnMedia ? .inherited : .secondary
        )
        symbolColoring = isOnMedia ? .inherited : .neutral
    }

    /// The symbols `flags` show, from the leading edge: protected, disappearing, pinned, starred. Edited shows in
    /// words, not as a symbol.
    static func symbols(for flags: TimestampLine.Flags) -> [Symbol] {
        [
            (TimestampLine.Flags.protected, Symbol(systemImage: "lock.fill", name: protected)),
            (.disappearing, Symbol(systemImage: "timer", name: disappearing)),
            (.pinned, Symbol(systemImage: "pin.fill", name: KitWords.pinned)),
            (.starred, Symbol(systemImage: "star.fill", name: starred))
        ]
        .filter { flags.contains($0.0) }
        .map(\.1)
    }

    /// What VoiceOver hears of the line: one element that joins its parts' words, each flag's name, "Edited", the
    /// time in full and the status, in the order they're drawn.
    static let accessibility = ViewAccessibility(element: .combined)

    /// The words VoiceOver hears of a line for `date`, `status` and `flags`, read in `calendar` and `timeZone`, the
    /// line's parts in the order it draws them: each flag's name, "Edited", the time in full and the status. For a
    /// view that reads its time in its own element, such as a thumbnail over whose picture the line sits, and hides
    /// the line.
    static func spokenWords(
        _ date: Date,
        status: DeliveryStatus?,
        flags: TimestampLine.Flags,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> [Text] {
        let marks = symbols(for: flags).map { Text($0.name) }
        let change = flags.contains(.edited) ? [Text(edited)] : []
        let time = Text(date, format: TimestampFormat.spokenStyle(calendar: calendar, timeZone: timeZone))
        return marks + change + [time] + (status.map { [Text($0.spokenName)] } ?? [])
    }

    /// "Edited".
    static var edited: LocalizedStringResource {
        LocalizedStringResource(
            "Edited",
            bundle: #bundle,
            comment: "Shown beside a message's time when it was changed after it was sent, and read by VoiceOver."
        )
    }

    /// "Starred".
    static var starred: LocalizedStringResource {
        LocalizedStringResource(
            "Starred",
            bundle: #bundle,
            comment: "VoiceOver's name for the star beside a message's time: the person starred the message."
        )
    }

    /// "Disappearing".
    static var disappearing: LocalizedStringResource {
        LocalizedStringResource(
            "Disappearing",
            bundle: #bundle,
            comment: "VoiceOver's name for the timer beside a message's time: the message disappears after a while."
        )
    }

    /// "Protected".
    static var protected: LocalizedStringResource {
        LocalizedStringResource(
            "Protected",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the lock beside a message's time: the message is protected, such as one that \
                can be seen only once or can't be forwarded.
                """
        )
    }
}

/// The room around a line's words: over media, the shade, the theme's surface over media in its small controls' shape
/// with the theme's smallest spaces inside it; on a bubble, ``TextMarkRoom`` above and below, so the vowel signs of
/// Devanagari, Tamil and Telugu stay inside the line.
private struct TimestampLineShade: ViewModifier {
    let isShown: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        if isShown {
            content
                .padding(.horizontal, theme.spacing.xSmall)
                .padding(.vertical, theme.spacing.xxSmall)
                .surface(.overlayOnMedia, in: theme.corners.smallControl)
        } else {
            content
                .textMarkRoom(.vertical)
        }
    }
}

#Preview("Timestamp line") {
    ThemesPreview {
        TimestampLine(.now)
        TimestampLine(.now, status: .read, flags: [.edited, .starred])
        TimestampLine(.now, status: .pending, flags: [.protected, .disappearing, .pinned])
        TimestampLine(.now, status: .read)
            .forcingAccessibility(.differentiatesWithoutColor)
        MediaBackdrop {
            TimestampLine(.now, status: .delivered, flags: [.starred], onMedia: true)
        }
        TimestampLine(.now, status: .read, flags: [.edited, .starred])
            .environment(\.layoutDirection, .rightToLeft)
    }
}
