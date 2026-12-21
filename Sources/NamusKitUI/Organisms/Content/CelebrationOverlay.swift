import NamusKitCore
import SwiftUI

/// A moment worth marking between people, over the other person's photo or video: a mutual match, a request
/// accepted, a connection made, with the faces of who it's between, the app's words and its next steps.
///
/// The app passes the title, such as "It's a match", a line under it, the faces, and one or two actions, such as "Send
/// a message" and "Keep browsing", and shows it over the other person's photo or video. It fills the space it's given
/// there on the surface the theme gives what sits over photos and video, in a rectangle. The faces sit in an
/// ``AvatarStack``, the words centred under them in a few large words and a line of running text, both in the
/// surface's colour, and the actions below, the first in the ``PrimaryButtonStyle`` and the second in the
/// ``SecondaryButtonStyle``. Where it doesn't all fit, as at the largest text sizes, it scrolls. It plays the theme's
/// success haptic as it shows. It fades in and out where whoever shows it animates the change, such as with
/// `withAnimation(theme.motion.animation(.emphasized))`; a full-screen cover brings it in as the system presents one.
/// Where the app asks, a short sparkle bursts behind the faces, or the words where there are none, as it shows: once,
/// as the theme's emphasized change, gone in under a second, as far as ``CelebrationOverlayTokens`` say. With Reduce
/// Motion it doesn't, and the words fade in alone.
///
/// Show it only over a photo or a video. Its surface is made for media: in the glass and immersive themes it's clear
/// glass over a light dimming layer, with white words, so over the app's own screens, which are often light, its words
/// don't reach the contrast text needs.
///
/// Show it above the screen's bars, as a full-screen cover does on iOS: then VoiceOver, the keyboard and touches stay
/// in it while it shows. Laid over one screen in place, the bars around that screen, such as a tab bar or a back
/// button, stay where people reach them, and a person can leave it by them.
///
/// ```swift
/// .fullScreenCover(item: $match) { match in
///     CelebrationOverlay(
///         Text("It's a match"),
///         message: Text("You and \(match.name) like each other."),
///         people: [Avatar(me.name, image: me.photo, size: .extraLarge),
///                  Avatar(match.name, image: match.photo, size: .extraLarge)],
///         primary: BarAction("Send a message") {
///             self.match = nil
///             openConversation(with: match)
///         },
///         secondary: BarAction("Keep browsing") { self.match = nil }
///     )
///     .background {
///         LoadedImage(match.photo, contentMode: .fill)
///             .ignoresSafeArea()
///     }
/// }
/// ```
///
/// - States: with a line under the title or without; one action or two; sparkling as it shows, then done, or with
///   Reduce Motion the words alone.
/// - Interactions: a tap on either action; VoiceOver's escape and the Escape key run the second, where it can be
///   taken.
///
/// VoiceOver reads it as a group marked modal, which keeps VoiceOver from the views beside it in their container, but
/// not from the views around that container, such as the bars of a screen it's laid over. As it appears, it asks
/// VoiceOver to move to its title, read as a heading, since the title is the app's words, which the kit can't speak for
/// it; the line under it and the actions follow, and the faces, read by name, come before it. VoiceOver's escape, and
/// the Escape key once the keyboard's focus is in it, run the second action, where there's one that can be taken.
/// VoiceOver never hears the sparkle. Every part wraps and grows with Dynamic Type, and it mirrors in right-to-left
/// languages.
///
/// It writes to the log under "ui.celebration-overlay": at notice as it shows, with how many faces, and as it goes; at
/// info a tap on either action, the second with whether its button, VoiceOver's escape or the Escape key asked. Never
/// its words or whose faces show.
///
/// Don't use it for a result someone waits on, such as a payment going through: that's a screen of its own. Don't use
/// it for every small success: a ``Toast`` says those. Don't let it sparkle over a choice a person still has to make.
///
/// - Made of: an ``AvatarStack``, the words in the display and body looks in the surface's colour, buttons in the
///   ``PrimaryButtonStyle`` and ``SecondaryButtonStyle`` with an ``Icon`` where an action has a symbol, and the
///   sparkle an ``Icon`` behind the faces, on the overlay-on-media
///   `surface(_:in:isSelected:isFocused:isInvalid:isInteractive:)`.
/// - Used by: an app's matches, accepted requests and connections made.
public struct CelebrationOverlay: View {
    private let title: Text
    private let message: Text?
    private let people: [Avatar]
    private let sparkles: Bool
    private let primary: BarAction
    private let secondary: BarAction?

    /// Creates the overlay.
    ///
    /// - Parameters:
    ///   - title: What happened, such as "It's a match".
    ///   - message: A line under it, such as "You and Ravi like each other."; nil, the default, for none.
    ///   - people: The faces of who it's between, such as the person using the app and the other person; none shows
    ///     no faces.
    ///   - sparkles: Whether a short sparkle bursts behind the faces as it shows, once, in under a second, such as for
    ///     a mutual match; never with Reduce Motion, where the words fade in alone. False, the default, for none. Never
    ///     for a payment going through, nor over a choice a person still has to make.
    ///   - primary: The next step, such as "Send a message".
    ///   - secondary: Another, such as "Keep browsing", which VoiceOver's escape and the Escape key also run; nil, the
    ///     default, for none.
    public init(
        _ title: Text,
        message: Text? = nil,
        people: [Avatar],
        sparkles: Bool = false,
        primary: BarAction,
        secondary: BarAction? = nil
    ) {
        self.title = title
        self.message = message
        self.people = people
        self.sparkles = sparkles
        self.primary = primary
        self.secondary = secondary
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var hasAppeared = false
    @AccessibilityFocusState private var isReadingTitle: Bool

    /// The overlay.
    public var body: some View {
        let events = CelebrationOverlayEvents(log: log)
        let accessibility = CelebrationOverlayLook.accessibility(canEscape: CelebrationOverlayLook.escapes(secondary))
        // Measured by height only, so the words wrap to the width the overlay gives them.
        ViewThatFits(in: .vertical) {
            content(events: events, centres: true)
            ScrollView {
                content(events: events, centres: false)
            }
        }
        .padding(theme.spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(.overlayOnMedia, in: Rectangle())
        .viewAccessibility(accessibility) { (_: CelebrationOverlayLook.Escape) in
            CelebrationOverlayLook.escape(secondary, source: .escape, events: events)
        }
        .onKeyPress(.escape) {
            CelebrationOverlayLook.escape(secondary, source: .keyboard, events: events) ? .handled : .ignored
        }
        .haptic(.success, trigger: hasAppeared)
        .motionTransition(.opacity)
        .onAppear {
            events.appeared(peopleCount: people.count)
            hasAppeared = true
            isReadingTitle = true
        }
        .onDisappear {
            events.disappeared()
        }
    }

    /// The faces, the words and the actions: in the middle of the space where it `centres`, else from the top.
    private func content(events: CelebrationOverlayEvents, centres: Bool) -> some View {
        VStack(spacing: theme.spacing.large) {
            if centres {
                Spacer(minLength: 0)
            }
            if !people.isEmpty {
                AvatarStack(people, maximum: people.count)
                    .background { sparkle }
            }
            VStack(spacing: theme.spacing.small) {
                title
                    .textLook(CelebrationOverlayLook.titleText)
                    .fixedSize(horizontal: false, vertical: true)
                    .viewAccessibility(CelebrationOverlayLook.titleAccessibility(title))
                    .accessibilityFocused($isReadingTitle)
                if let message {
                    message
                        .textLook(CelebrationOverlayLook.messageText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.center)
            .background {
                if people.isEmpty {
                    sparkle
                }
            }
            if centres {
                Spacer(minLength: 0)
            }
            VStack(spacing: theme.spacing.small) {
                Button(role: primary.role) {
                    CelebrationOverlayLook.primary(primary, events: events)
                } label: {
                    label(of: primary)
                }
                .buttonStyle(.primary)
                .disabled(!primary.isEnabled)
                if let secondary {
                    Button(role: secondary.role) {
                        CelebrationOverlayLook.secondary(secondary, source: .button, events: events)
                    } label: {
                        label(of: secondary)
                    }
                    .buttonStyle(.secondary)
                    .disabled(!secondary.isEnabled)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The short sparkle, where the app asked for one and motion isn't reduced.
    @ViewBuilder
    private var sparkle: some View {
        if CelebrationOverlayLook.playsSparkle(sparkles, motion: theme.motion) {
            CelebrationSparkle()
        }
    }

    /// An action's title, after its symbol where it has one, across the overlay's width.
    private func label(of action: BarAction) -> some View {
        Group {
            if let systemImage = action.systemImage {
                Label {
                    action.title
                } icon: {
                    Icon(systemImage: systemImage, coloring: .inherited)
                }
            } else {
                action.title
            }
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Celebration overlay") {
    ThemesPreview {
        CelebrationOverlay(
            Text(verbatim: "It's a match"),
            message: Text(verbatim: "You and Ravi like each other."),
            people: [Avatar("Asha", size: .extraLarge), Avatar("Ravi", size: .extraLarge)],
            primary: BarAction(String("Send a message")) {},
            secondary: BarAction(String("Keep browsing")) {}
        )
        .frame(width: 360, height: 560)
    }
}
