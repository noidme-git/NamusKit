import NamusKitCore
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
    /// - Used by: an app's photos and details shared only once allowed.
    ///
    /// - Parameters:
    ///   - isConcealed: Whether the view is hidden.
    ///   - label: What shows over the hidden view, and what VoiceOver reads for it, such as when it will show.
    public func concealed(_ isConcealed: Bool, label: Text) -> some View {
        modifier(ConcealedModifier(isConcealed: isConcealed, label: label))
    }

    /// Hides this view as `concealed(_:label:)` does, with nothing over it: for a kit view that draws the lock and
    /// its words beside the hidden view, where they show at any height, and where VoiceOver reads them in its place.
    func concealed(_ isConcealed: Bool) -> some View {
        modifier(ConcealedModifier(isConcealed: isConcealed, label: nil))
    }
}

/// The blur over hidden content, the cover with the lock and the label where there is one, and what changing them
/// writes.
private struct ConcealedModifier: ViewModifier {
    let isConcealed: Bool
    let label: Text?

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .visualEffect { [isConcealed] effect, proxy in
                effect.blur(radius: ConcealedLook.blurRadius(isConcealed: isConcealed, size: proxy.size))
            }
            .allowsHitTesting(!isConcealed)
            .viewAccessibility(ConcealedLook.contentAccessibility(isConcealed: isConcealed))
            .overlay {
                if isConcealed, let label {
                    ConcealedCover(label: label)
                        .motionTransition(.opacity)
                }
            }
            .clipShape(ConcealedClip(isConcealed: isConcealed))
            .motion(.standard, value: isConcealed)
            .onChange(of: isConcealed) { wasConcealed, isConcealed in
                ConcealedEvents(log: log).changed(from: wasConcealed, to: isConcealed)
            }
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

/// What concealed content is clipped to: its own bounds while it's hidden, so the blur's spread and the cover stay
/// inside them, and no bounds while it's shown, so nothing it draws past its edges is cut.
struct ConcealedClip: Shape {
    /// Whether the content is hidden.
    var isConcealed: Bool

    nonisolated func path(in rect: CGRect) -> Path {
        Path(isConcealed ? rect : .infinite)
    }
}

/// What hidden content looks like, and what VoiceOver hears of it.
enum ConcealedLook {
    /// What VoiceOver hears of the content: nothing while it's hidden, never what's hidden; itself once it's shown.
    static func contentAccessibility(isConcealed: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: isConcealed)
    }

    /// What VoiceOver hears of the cover over hidden content: one element, the app's label, such as when it will show.
    static func coverAccessibility(label: Text) -> ViewAccessibility {
        .reading(.given(label))
    }

    /// "Hidden": what VoiceOver reads for anything hidden until the person may see it, after an image's label or as a
    /// detail's value. The one place the word is declared, so it has one translator's comment.
    static var hidden: LocalizedStringResource {
        LocalizedStringResource(
            "Hidden",
            bundle: #bundle,
            comment: """
                What VoiceOver reads for anything hidden until the person may see it: after an image's label, or as \
                the value of a detail such as a profile's income.
                """
        )
    }

    /// The symbol for anything hidden until the person may see it: a lock. The one place it's decided; a hidden
    /// image's placeholder shows it too.
    static let symbol = "lock.fill"

    /// The cover's type: the footnote style, semibold, in the colour of what it sits on.
    static let text = TextLook(.label, textStyle: .footnote, coloring: .inherited)

    /// The share of a view's longer side that its blur spreads over while hidden: an eighth, which leaves a photo
    /// only colours and a line of text nothing.
    static let blurShare: CGFloat = 1.0 / 8

    /// The blur over a view of `size`: in proportion to its longer side while concealed, and none while shown.
    static func blurRadius(isConcealed: Bool, size: CGSize) -> CGFloat {
        guard isConcealed else { return 0 }
        let side = max(size.width, size.height)
        return side.isFinite ? max(side, 0) * blurShare : 0
    }
}

/// What concealed content writes to the log, under "ui.concealed": each change between hidden and shown.
struct ConcealedEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.concealed"

    /// Events written to `log`, under the concealed content's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The content went from hidden or shown to the other.
    func changed(from wasConcealed: Bool, to isConcealed: Bool) {
        guard wasConcealed != isConcealed else { return }
        log.debug("concealment from=\(public: Self.name(wasConcealed)) to=\(public: Self.name(isConcealed))")
    }

    /// "concealed" or "shown".
    private static func name(_ isConcealed: Bool) -> String {
        isConcealed ? "concealed" : "shown"
    }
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
