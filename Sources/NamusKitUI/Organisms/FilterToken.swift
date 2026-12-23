import NamusKitCore
import SwiftUI

/// A filter that's applied, as a chip with a button that removes it: "Red ×", "Under ₹500 ×".
///
/// The chip is drawn in the accent's quiet colours, the colour of what's applied, and its remove button is the kit's
/// borderless icon button, small, at the chip's trailing end, taking taps over at least ``HitArea/minimumSize``. Its
/// tone and the button's symbol come from ``FilterTokenTokens``, and the rest of the chip from ``ChipTokens``.
///
/// ```swift
/// ForEach(applied) { filter in
///     FilterToken(filter.title, id: filter.id) { selection.remove(filter) }
/// }
/// ```
///
/// VoiceOver reads the chip's words, then the button, "Remove filter Red"; Voice Control answers to that and to
/// "Remove Red", and the button shows the theme's focus ring under a keyboard. A ``FilterBar`` token titled by a range
/// or a rating, "500 – 2,000", reads its facet first, "Price, From 500 to 2,000", and its button is named by the
/// facet, "Remove filter Price"; a rating's leads with a star, which VoiceOver skips.
///
/// It writes to the log under "ui.filter-token", at info, each time a person removes it, with its identifier
/// redacted when the app gives one; never its words. The button writes its own tap under "ui.icon-button".
///
/// Don't use it for a choice people turn on: that's a chip toggle in a ``ChipGroup``. Don't use it for an action
/// that isn't removing what it names.
///
/// - Made of: a ``Chip`` with an ``IconButton`` as its accessory.
/// - Used by: ``FilterBar``, and an app's own lists of applied filters.
public struct FilterToken: View {
    private let title: Text
    private let reading: ViewAccessibility.Words?
    private let name: Text
    private let systemImage: String?
    private let id: String?
    private let onRemove: () -> Void

    /// Creates a filter token titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The filter's words, such as "Red".
    ///   - id: What identifies the filter, such as a facet option's identifier, which the log writes redacted; none by
    ///     default.
    ///   - onRemove: What removing it does.
    public init(_ titleKey: LocalizedStringKey, id: String? = nil, onRemove: @escaping () -> Void) {
        self.init(title: Text(titleKey), id: id, onRemove: onRemove)
    }

    /// Creates a filter token titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, id: String? = nil, onRemove: @escaping () -> Void) {
        self.init(title: Text(titleResource), id: id, onRemove: onRemove)
    }

    /// Creates a filter token titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, id: String? = nil, onRemove: @escaping () -> Void) {
        self.init(title: Text(title), id: id, onRemove: onRemove)
    }

    /// Creates a filter token titled by a `Text` you have formatted or styled.
    public init(_ title: Text, id: String? = nil, onRemove: @escaping () -> Void) {
        self.init(title: title, id: id, onRemove: onRemove)
    }

    private init(title: Text, id: String?, onRemove: @escaping () -> Void) {
        self.init(title: title, reading: nil, name: title, systemImage: nil, id: id, onRemove: onRemove)
    }

    /// A token whose `title` doesn't name the filter alone, such as a range's "500 – 2,000": VoiceOver reads its
    /// chip by `reading`, such as "Price, From 500 to 2,000", and its remove button is named by `name`, "Remove filter
    /// Price", which Voice Control answers to; `systemImage`, such as a rating's star, leads its title as the chip's
    /// symbol, which VoiceOver skips. Internal: ``FilterBar`` titles a range's and a rating's tokens so.
    init(
        title: Text,
        reading: ViewAccessibility.Words?,
        name: Text,
        systemImage: String?,
        id: String?,
        onRemove: @escaping () -> Void
    ) {
        self.title = title
        self.reading = reading
        self.name = name
        self.systemImage = systemImage
        self.id = id
        self.onRemove = onRemove
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The filter token.
    public var body: some View {
        let tokens = theme.components.filterToken
        var chip = Chip(title, systemImage: systemImage, tone: tokens.tone ?? .accent) {
            IconButton(
                title: FilterTokenLook.removeName(name),
                otherNames: [FilterTokenLook.otherRemoveName(name)],
                systemImage: tokens.removeSymbol ?? FilterTokenLook.removeSymbol,
                style: .borderless(tokens.tone ?? .accent),
                role: nil
            ) {
                FilterTokenLook.remove(id: id, events: FilterTokenEvents(log: log), onRemove: onRemove)
            }
            .controlSize(.mini)
        }
        chip.titleReading = reading
        return chip
    }
}

/// What a filter token's remove button is called, and what it does.
enum FilterTokenLook {
    /// The remove button's symbol, unless the tokens give another: an X.
    static let removeSymbol = "xmark"

    /// "Remove filter Red": the remove button's name, which VoiceOver reads and Voice Control shows.
    static func removeName(_ title: Text) -> Text {
        Text(
            "Remove filter \(title)",
            bundle: #bundle,
            comment: "The spoken name of the X button on an applied filter, then the filter's words: Remove filter Red."
        )
    }

    /// "Remove Red": another name Voice Control answers to for the remove button, in the kit's words for every such
    /// button.
    static func otherRemoveName(_ title: Text) -> Text {
        KitWords.remove(title)
    }

    /// What removing does: writes it to `events`, then runs `onRemove`.
    static func remove(id: String?, events: FilterTokenEvents, onRemove: () -> Void) {
        events.removed(id: id)
        onRemove()
    }
}

/// What a filter token writes to the log, under "ui.filter-token": a person removing it, with its identifier redacted.
struct FilterTokenEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.filter-token"

    /// Events written to `log`, under the filter token's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person removed the filter `id` identifies, or one the app gave no identifier.
    func removed(id: String?) {
        if let id {
            log.info("removed facet=\(redacted: id)")
        } else {
            log.info("removed")
        }
    }
}

#Preview("Filter token") {
    ThemesPreview {
        FilterToken(String("Red")) {}
        FilterToken(String("Under ₹500")) {}
        FilterToken(String("4★ & up")) {}
            .componentTokens(\.filterToken, FilterTokenTokens(tone: .success))
    }
}
