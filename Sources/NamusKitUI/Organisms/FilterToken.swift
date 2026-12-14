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
/// "Remove Red", and the button shows the theme's focus ring under a keyboard.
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
        self.title = title
        self.id = id
        self.onRemove = onRemove
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The filter token.
    public var body: some View {
        let tokens = theme.components.filterToken
        Chip(title, tone: tokens.tone ?? .accent) {
            IconButton(
                title: FilterTokenLook.removeName(title),
                otherNames: [FilterTokenLook.otherRemoveName(title)],
                systemImage: tokens.removeSymbol ?? FilterTokenLook.removeSymbol,
                style: .borderless(tokens.tone ?? .accent),
                role: nil
            ) {
                FilterTokenLook.remove(id: id, events: FilterTokenEvents(log: log), onRemove: onRemove)
            }
            .controlSize(.mini)
        }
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

    /// "Remove Red": another name Voice Control answers to for the remove button.
    static func otherRemoveName(_ title: Text) -> Text {
        Text(
            "Remove \(title)",
            bundle: #bundle,
            comment: "Another name Voice Control answers to for the X button on an applied filter: Remove Red."
        )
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
