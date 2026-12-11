import NamusKitCore
import SwiftUI

extension View {
    /// Draws a text field (or a secure field, a text editor, or another input) as a field: padded for the theme's
    /// density, at least as tall as a row, on the theme's ``SurfaceRole/field`` surface. At rest its edge is the
    /// theme's field edge, which people can see at 3:1 on any background where there is one; while focused it's the
    /// accent, and while invalid, danger.
    ///
    /// It replaces the field's own border, so the field takes `.textFieldStyle(.plain)`. Pass the focus from the
    /// field's `@FocusState`, and say why a field is invalid in words near it: colour alone doesn't tell everyone, and
    /// VoiceOver reads the field as the system does. With Differentiate Without Color on, an invalid field also shows
    /// an exclamation mark at its trailing edge, since its edge differs from a focused one's only in colour.
    ///
    /// ```swift
    /// TextField("Email", text: $email)
    ///     .focused($isEmailFocused)
    ///     .fieldSurface(isFocused: isEmailFocused, isInvalid: !email.isEmpty && !isValid(email))
    /// ```
    ///
    /// It's the kit's one way to draw an input people type into, and the one that writes an input's state to the log:
    /// under "ui.field", a field that turns invalid, or shows up invalid, at warning, and focus changes and a field
    /// that turns valid again at debug. Never what's typed in it.
    ///
    /// `.surface(.field, isFocused:isInvalid:)` only draws a field's surface, with no padding and no log.
    ///
    /// Don't put the field's label or its help inside the surface: lay them out beside or around it, where VoiceOver
    /// reads them with the field.
    ///
    /// - Made of: the kit's field layout: padding, a row's height and the field surface, with its edge's motion; an
    ///   ``Icon`` after the input while it's invalid, with Differentiate Without Color.
    /// - Used by: an app's text fields, secure fields and editors.
    public func fieldSurface(isFocused: Bool = false, isInvalid: Bool = false) -> some View {
        fieldSurface(isFocused: isFocused, isInvalid: isInvalid, category: FieldEvents.category)
    }

    /// Draws this input as a field, as `fieldSurface(isFocused:isInvalid:)` does, writing its focus and validity under
    /// `category`: a kit input's own, such as the phone number field's, so every input says its state one way.
    func fieldSurface(isFocused: Bool, isInvalid: Bool, category: String) -> some View {
        modifier(FieldSurfaceModifier(isFocused: isFocused, isInvalid: isInvalid, category: category))
    }

    /// Lays this view out as a field, and draws it as one, writing nothing: padded for the theme's density, at least as
    /// tall as a row, on the ``SurfaceRole/field`` surface, its edge moving in the theme's quick motion as its focus
    /// and validity change.
    ///
    /// The one owner of a field's layout: `fieldSurface(isFocused:isInvalid:)` uses it for a whole input, and a part of
    /// an input, such as one box of a code, uses it alone, since its owner writes the input's state once, not once
    /// per part.
    func fieldLayout(isFocused: Bool, isInvalid: Bool) -> some View {
        modifier(FieldLayout(isFocused: isFocused, isInvalid: isInvalid))
    }
}

/// A field's padding, height, surface and edge motion.
private struct FieldLayout: ViewModifier {
    let isFocused: Bool
    let isInvalid: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, FieldLook.horizontalPadding(theme.spacing))
            .padding(.vertical, FieldLook.verticalPadding(theme.spacing))
            .frame(minHeight: theme.density.minimumRowHeight)
            .surface(.field, isFocused: isFocused, isInvalid: isInvalid, isInteractive: true)
            .animation(
                theme.motion.animation(.quick),
                value: SurfaceEdge(isSelected: false, isFocused: isFocused, isInvalid: isInvalid)
            )
    }
}

/// A text field laid out as a field, and what its focus and validity write.
private struct FieldSurfaceModifier: ViewModifier {
    let isFocused: Bool
    let isInvalid: Bool
    let category: String

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        let symbol = FieldLook.symbol(
            isInvalid: isInvalid,
            differentiatesWithoutColor: theme.differentiatesWithoutColor
        )
        HStack(spacing: theme.spacing.small) {
            content
                .textFieldStyle(.plain)
            if let symbol {
                Icon(systemImage: symbol, coloring: .danger)
            }
        }
        .fieldLayout(isFocused: isFocused, isInvalid: isInvalid)
        .onChange(of: isFocused) { [category] _, isFocused in
            FieldEvents(log: log, category: category).focusChanged(isFocused: isFocused)
        }
        .onChange(of: isInvalid, initial: true) { [category] wasInvalid, isInvalid in
            FieldEvents(log: log, category: category).validityChanged(from: wasInvalid, to: isInvalid)
        }
    }
}

/// A field's padding, and what marks its state besides its edge.
enum FieldLook {
    /// The space between a field's input and its leading and trailing edges, at the spacing `spacing`.
    static func horizontalPadding(_ spacing: Spacing) -> CGFloat {
        spacing.medium
    }

    /// The space between a field's input and its top and bottom edges, at the spacing `spacing`.
    static func verticalPadding(_ spacing: Spacing) -> CGFloat {
        spacing.small
    }

    /// The symbol after an input while it's invalid and states must show by more than colour
    /// (`differentiatesWithoutColor`): an exclamation mark, as the edge of an invalid field differs from a focused
    /// one's only in colour; nil otherwise. VoiceOver skips it: the app's words near the field say why it's invalid.
    static func symbol(isInvalid: Bool, differentiatesWithoutColor: Bool) -> String? {
        isInvalid && differentiatesWithoutColor ? "exclamationmark.circle.fill" : nil
    }
}

/// What a field writes to the log, under "ui.field": its focus and validity, as `fieldSurface(isFocused:isInvalid:)`
/// sees them change. The kit's own inputs, such as a phone number field, write the same events under their own
/// category, so every input says its state one way.
struct FieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.field"

    /// Events written to `log`, under the field's category.
    init(log: Log) {
        self.init(log: log, category: Self.category)
    }

    /// Events written to `log`, under `category`: an input's own, such as the phone number field's.
    init(log: Log, category: String) {
        self.log = log.component(category)
    }

    /// The field gained or lost focus.
    func focusChanged(isFocused: Bool) {
        log.debug("focusChanged isFocused=\(isFocused)")
    }

    /// The field's validity went from `wasInvalid` to `isInvalid`, or, when the two are the same, the field appeared
    /// with it: an invalid field is a warning, a field valid again a debug entry, and a valid field nothing.
    func validityChanged(from wasInvalid: Bool, to isInvalid: Bool) {
        if isInvalid {
            log.warning("invalid")
        } else if wasInvalid {
            log.debug("valid")
        }
    }

    /// The reason the input is invalid went from `previous` to `reason`, or, when the two are the same, the input
    /// appeared with it: a reason is a warning that names it, a field valid again a debug entry, and a valid field
    /// nothing. Never the app's words for it.
    func validationChanged(from previous: ValidationMessage.Reason?, to reason: ValidationMessage.Reason?) {
        if let reason {
            log.warning("invalid reason=\(name: reason)")
        } else if previous != nil {
            log.debug("valid")
        }
    }
}

#Preview("Field surface") {
    ThemesPreview {
        VStack {
            TextField(text: .constant("")) { Text(verbatim: "Email") }
                .fieldSurface()
            TextField(text: .constant("ada@example.com")) { Text(verbatim: "Email") }
                .fieldSurface(isFocused: true)
            TextField(text: .constant("ada@")) { Text(verbatim: "Email") }
                .fieldSurface(isInvalid: true)
            TextField(text: .constant("ada@")) { Text(verbatim: "Email") }
                .fieldSurface(isInvalid: true)
                .forcingAccessibility(.differentiatesWithoutColor)
        }
    }
}
