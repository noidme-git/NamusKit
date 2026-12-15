import SwiftUI

extension View {
    /// Hides this view until the person may see it, such as a photo or a phone number shared only once a request is
    /// accepted: blurred past recognition, with a lock and `label`, saying when it shows, over it.
    ///
    /// While concealed, the view is blurred in proportion to its size, so a line of text is as unreadable as a
    /// photo, and the blur and what's over it stay inside the view's bounds; it takes no taps, and VoiceOver skips it
    /// and reads `label` instead, never what's hidden. The lock and the label sit on the theme's
    /// ``SurfaceRole/floatingControl`` surface, which reads over any picture in every theme, the label wrapping to the
    /// view's width. Where the view is too short for both, the lock shows alone on the surface, and where it's too
    /// short even for that, such as a line of text, the lock alone. The change between hidden and shown moves as the
    /// theme's motion does.
    ///
    /// ```swift
    /// photo
    ///     .concealed(!canViewPhotos, label: Text("Visible once you accept"))
    ///
    /// Text(phoneNumber)
    ///     .concealed(!isConnected, label: Text("Shared after you connect"))
    /// ```
    ///
    /// Don't rely on it to keep anything private: it only hides what's on the screen. Keep what the person may not see
    /// off the device until they may, and conceal a placeholder or a blurred preview made on the server meanwhile.
    ///
    /// It writes to the log under "ui.concealed", at debug, each time the view is hidden or shown again; never the
    /// label.
    ///
    /// - Made of: a blur, an ``Icon`` of a lock and the app's label on the theme's floating-control surface.
    /// - Used by: ``FactRow``, ``GatedContent``, ``LoadedImage``'s hidden previews, ``ProfilePhotoGallery``'s and
    ///   ``ProfileTile``'s hidden photos, and an app's photos and details shared only once allowed.
    ///
    /// - Parameters:
    ///   - isConcealed: Whether the view is hidden.
    ///   - label: What shows over the hidden view, and what VoiceOver reads for it, such as when it will show.
    public func concealed(_ isConcealed: Bool, label: Text) -> some View {
        concealed(isConcealed, cover: ConcealedCover(label: label))
    }
}

/// The lock and the label on the floating surface, the label wrapped to the view's width; the lock alone on it where
/// the view is too short for both; or the lock by itself where it's too short even for that. One element, which
/// VoiceOver reads by the label.
private struct ConcealedCover: View {
    let label: Text

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        // Measured by height only, so the label wraps to the width the view gives it rather than counting as one line.
        ViewThatFits(in: .vertical) {
            panel {
                VStack(spacing: theme.spacing.xSmall) {
                    lock(.inherited)
                    label.multilineTextAlignment(.center)
                }
            }
            panel { lock(.inherited) }
            lock(.neutral)
        }
        .textLook(ConcealedLook.text)
        .viewAccessibility(ConcealedLook.coverAccessibility(label: label))
    }

    /// The lock, in `coloring`: the surface's colour on the panel, the colour for marks by itself.
    private func lock(_ coloring: Icon.Coloring) -> some View {
        Icon(systemImage: ConcealedLook.symbol, coloring: coloring)
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let padding = theme.sizes.controlPadding(.small)
        return content()
            .padding(.horizontal, padding.horizontal)
            .padding(.vertical, padding.vertical)
            .surface(.floatingControl)
            .padding(theme.spacing.xSmall)
    }
}

extension ConcealedLook {
    /// What VoiceOver hears of the cover over hidden content: one element, the app's label, such as when it will show.
    static func coverAccessibility(label: Text) -> ViewAccessibility {
        .reading(.given(label))
    }

    /// The cover's type: the footnote style, semibold, in the colour of what it sits on.
    static let text = TextLook(.label, textStyle: .footnote, coloring: .inherited)
}

#Preview("Concealed") {
    ThemesPreview {
        Image(systemName: "person.crop.square.fill")
            .resizable()
            .scaledToFit()
            .frame(width: 120, height: 120)
            .concealed(true, label: Text(verbatim: "Visible once you accept"))
        Text(verbatim: "+44 20 7946 0000")
            .concealed(true, label: Text(verbatim: "Shared after you connect"))
        Text(verbatim: "+44 20 7946 0000")
            .concealed(false, label: Text(verbatim: "Shared after you connect"))
    }
}
