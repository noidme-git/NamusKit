import NamusKitCore
import SwiftUI

extension View {
    /// Hides this view until the person may see it, such as a photo or a phone number shared only once a request is
    /// accepted: blurred past recognition, with a lock and `label`, saying when it shows, over it.
    ///
    /// While concealed, the view is blurred in proportion to its size, so a line of text is as unreadable as a
    /// photo; it takes no taps, and VoiceOver skips it and reads `label` instead, never what's hidden. The lock and
    /// the label sit on the theme's ``SurfaceRole/floatingControl`` surface, which reads over any picture in every
    /// theme; where the view is too small for both, the lock shows alone. The change between hidden and shown moves
    /// as the theme's motion does.
    ///
    /// ```swift
    /// photo
    ///     .concealed(!canViewPhotos, label: Text("Visible once you accept"))
    ///
    /// Text(phoneNumber)
    ///     .concealed(!isConnected, label: Text("Shared after you connect"))
    /// ```
    ///
    /// It only hides what's on the screen. Keep what the person may not see off the device until they may, and
    /// conceal a placeholder or a blurred preview made on the server meanwhile.
    ///
    /// It writes to the log under "ui.concealed", at debug, each time the view is hidden or shown again; never the
    /// label.
    ///
    /// - Parameters:
    ///   - isConcealed: Whether the view is hidden.
    ///   - label: What shows over the hidden view, and what VoiceOver reads for it, such as when it will show.
    public func concealed(_ isConcealed: Bool, label: Text) -> some View {
        modifier(ConcealedModifier(isConcealed: isConcealed, label: label))
    }
}

/// The blur over hidden content, the cover with the lock and the label, and what changing them writes.
private struct ConcealedModifier: ViewModifier {
    let isConcealed: Bool
    let label: Text

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .visualEffect { [isConcealed] effect, proxy in
                effect.blur(radius: ConcealedLook.blurRadius(isConcealed: isConcealed, size: proxy.size))
            }
            .allowsHitTesting(!isConcealed)
            .accessibilityHidden(isConcealed)
            .overlay {
                if isConcealed {
                    ConcealedCover(label: label)
                        .motionTransition(.opacity)
                }
            }
            .motion(.standard, value: isConcealed)
            .onChange(of: isConcealed) { wasConcealed, isConcealed in
                ConcealedEvents(log: log).changed(from: wasConcealed, to: isConcealed)
            }
    }
}

/// The lock and the label on the floating surface, or the lock alone where both don't fit: one element, which
/// VoiceOver reads by the label.
private struct ConcealedCover: View {
    let label: Text

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ViewThatFits {
            panel {
                VStack(spacing: theme.spacing.xSmall) {
                    lock
                    label.multilineTextAlignment(.center)
                }
            }
            panel {
                HStack(spacing: theme.spacing.xSmall) {
                    lock
                    label.lineLimit(1)
                }
            }
            panel { lock }
        }
        .font(theme.typography.font(.footnote).weight(.semibold))
        .padding(theme.spacing.xSmall)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var lock: some View {
        Image(systemName: ConcealedLook.symbol)
            .accessibilityHidden(true)
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let padding = theme.density.controlPadding(.small)
        return content()
            .padding(.horizontal, padding.horizontal)
            .padding(.vertical, padding.vertical)
            .surface(.floatingControl)
    }
}

/// What hidden content looks like.
enum ConcealedLook {
    /// The SF Symbol over hidden content.
    static let symbol = "lock.fill"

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

    /// Events written to `log`, under the concealed content's category.
    init(log: Log) {
        self.log = log.component(.concealed)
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
