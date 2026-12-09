import NamusKitCore
import SwiftUI

extension View {
    /// Draws a text field (or a secure field, a text editor, or another input) as a field: padded for the theme's
    /// density, at least as tall as a row, on the theme's ``SurfaceRole/field`` surface. At rest its edge is the
    /// theme's field edge, which people can see at 3:1 on any background where there is one; while focused it's the
    /// accent, and while invalid, danger.
    ///
    /// It replaces the field's own border, so the field takes `.textFieldStyle(.plain)`. Pass the focus from the
    /// field's `@FocusState`, and say why a field is invalid in words near it: colour alone doesn't tell everyone.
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
    /// - Made of: the kit's field layout: padding, a row's height and the field surface, with its edge's motion.
    /// - Used by: an app's text fields, secure fields and editors.
    public func fieldSurface(isFocused: Bool = false, isInvalid: Bool = false) -> some View {
        modifier(FieldSurfaceModifier(isFocused: isFocused, isInvalid: isInvalid))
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
            .padding(.horizontal, theme.spacing.medium)
            .padding(.vertical, theme.spacing.small)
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

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .fieldLayout(isFocused: isFocused, isInvalid: isInvalid)
            .onChange(of: isFocused) { _, isFocused in
                FieldEvents(log: log).focusChanged(isFocused: isFocused)
            }
            .onChange(of: isInvalid, initial: true) { wasInvalid, isInvalid in
                FieldEvents(log: log).validityChanged(from: wasInvalid, to: isInvalid)
            }
    }
}

/// What a field writes to the log, under "ui.field": its focus and validity, as `fieldSurface(isFocused:isInvalid:)`
/// sees them change.
struct FieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.field"

    /// Events written to `log`, under the field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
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
}
