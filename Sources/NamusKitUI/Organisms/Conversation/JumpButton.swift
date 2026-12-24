import NamusKitCore
import SwiftUI

/// The floating button that goes back to the newest item in a conversation or a feed, with how many came since.
///
/// ```swift
/// if !isAtNewest {
///     JumpButton(newCount: unseen) {
///         scrollToNewest()
///     }
/// }
/// ```
///
/// - States: shown, with or without a count, the count in the tokens' tone; the app leaves it out at the newest, and
///   it comes and goes with the theme's motion.
/// - Interactions: a tap runs `action`.
///
/// VoiceOver and Voice Control call it "Scroll to Newest", and VoiceOver reads the count after it, "3 new". It shows
/// the theme's focus ring and takes taps over at least ``HitArea/minimumSize``. It writes to the log under
/// "ui.jump-button", at info, each tap, with whether there were new items: never how many.
///
/// Don't use it to page or to go to the oldest: it goes to the newest only.
///
/// - Made of: an ``IconButton`` in the floating style with a down chevron, and its count over the middle of its top
///   edge.
/// - Used by: an app's conversations and feeds.
public struct JumpButton: View {
    private let newCount: Int
    private let action: () -> Void

    /// Creates a jump button.
    ///
    /// - Parameters:
    ///   - newCount: How many items came since the person scrolled away; 0, the default, shows no count.
    ///   - action: What a tap does: scroll to the newest item.
    public init(newCount: Int = 0, action: @escaping () -> Void) {
        self.newCount = newCount
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The button.
    public var body: some View {
        let tokens = theme.components.jumpButton
        IconButton(
            title: Text(JumpButtonLook.name),
            systemImage: "chevron.down",
            style: .floating,
            role: nil,
            badge: JumpButtonLook.badge(newCount: newCount, tone: tokens.resolvedBadgeTone)
        ) {
            Self.tap(newCount: newCount, events: JumpButtonEvents(log: log), action: action)
        }
        .controlSize(tokens.resolvedControlSize)
        .motionTransition(.opacity.combined(with: .scale(0.8)))
    }

    /// What a tap does: writes whether there were new items, then runs `action`.
    static func tap(newCount: Int, events: JumpButtonEvents, action: () -> Void) {
        events.tapped(hadNew: newCount > 0)
        action()
    }
}

/// What VoiceOver hears of a jump button and where its count sits: pure value code, which writes nothing to the log.
enum JumpButtonLook {
    /// The count over the middle of the button's top edge, half above it, in `tone`: how many came since, which
    /// VoiceOver reads as "3 new".
    static func badge(newCount: Int, tone: Tone) -> IconButtonBadge {
        IconButtonBadge(count: newCount, tone: tone, placement: .topCentre, spoken: .kit(KitWords.newCount(newCount)))
    }

    /// What VoiceOver hears of the button: "Scroll to Newest", then "3 new" when there's a count, whatever its tone.
    static func accessibility(newCount: Int) -> ViewAccessibility {
        IconButton.accessibility(title: Text(name), badge: badge(newCount: newCount, tone: .accent))
    }

    /// "Scroll to Newest".
    static var name: LocalizedStringResource {
        LocalizedStringResource(
            "Scroll to Newest",
            bundle: #bundle,
            comment: "The name of the floating button that scrolls a conversation or a feed back to its newest item."
        )
    }
}

/// What a jump button writes to the log, under "ui.jump-button": each tap, with whether there were new items. Never
/// how many.
struct JumpButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.jump-button"

    /// Events written to `log`, under the jump button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button, when there were new items if `hadNew`.
    func tapped(hadNew: Bool) {
        log.info("tapped hadNew=\(hadNew)")
    }
}

#Preview("Jump button") {
    ThemesPreview {
        JumpButton {}
        JumpButton(newCount: 3) {}
        JumpButton(newCount: 250) {}
    }
}
