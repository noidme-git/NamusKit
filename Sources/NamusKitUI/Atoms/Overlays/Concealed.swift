import NamusKitCore
import SwiftUI

extension View {
    /// Hides this view as `concealed(_:label:)` does, with nothing over it: for a kit view that draws the lock and
    /// its words beside the hidden view, where they show at any height, and where VoiceOver reads them in its place.
    func concealed(_ isConcealed: Bool) -> some View {
        modifier(ConcealedModifier<EmptyView>(isConcealed: isConcealed, cover: nil))
    }

    /// Hides this view as `concealed(_:)` does, with `cover` over it while it's hidden, fading in and out with it and
    /// kept inside the view's bounds with the blur: how `concealed(_:label:)` puts its lock and label over the view.
    func concealed(_ isConcealed: Bool, cover: some View) -> some View {
        modifier(ConcealedModifier(isConcealed: isConcealed, cover: cover))
    }
}

/// The blur over hidden content, the cover over it where there is one, and what changing them writes.
private struct ConcealedModifier<Cover: View>: ViewModifier {
    let isConcealed: Bool
    let cover: Cover?

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .visualEffect { [isConcealed] effect, proxy in
                effect.blur(radius: ConcealedLook.blurRadius(isConcealed: isConcealed, size: proxy.size))
            }
            .allowsHitTesting(!isConcealed)
            .viewAccessibility(ConcealedLook.contentAccessibility(isConcealed: isConcealed))
            .overlay {
                if isConcealed, let cover {
                    cover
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
