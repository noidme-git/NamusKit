import SwiftUI

/// The templates' full-bleed stage: the app's media edge to edge, under the bars and the safe areas, the template's
/// content over it, and chrome pinned at the top and the bottom, inside the safe areas, which can fade away together.
///
/// The one owner of a screen drawn over media, such as a call over its video or a stack of cards: the content keeps
/// clear of the chrome, so a view snapped to a corner rests between them, unless the template lets it reach past the
/// chrome at some edges, as cards reach under their floating bar. Over media, the chrome's words lie on the theme's
/// legibility scrim, so they read on any picture; without media, it sits on the frame's background. Hidden chrome
/// fades in the theme's standard motion, takes no taps, and VoiceOver skips it; shown, each bar is a group VoiceOver
/// reads in order, the top bar first and the bottom bar last.
///
/// Where the chrome can hide, the template gives the stage what shows and hides it, and the stage is the one owner of
/// bringing it back. A tap anywhere on the stage runs it: on the content, on a part of it with no tap of its own, such
/// as a participant's video, on nothing at all, and where the hidden chrome was; a part with a tap of its own, such as
/// a button, keeps it. While the chrome is hidden, one button over the media, "Show controls", which Voice Control and
/// Full Keyboard Access reach, as they reach nothing in the hidden chrome, brings it back.
struct TemplateStage<Media: View, Content: View, Top: View, Bottom: View>: View {
    /// Whether the chrome shows.
    var isChromeShown = true
    /// What a tap on the stage runs to show or hide the chrome, where it can hide; nil where it can't. Given or nil
    /// for the stage's life: the taps it takes are part of the stage's structure.
    var togglesChrome: (@MainActor () -> Void)?
    /// The edges the content reaches past the chrome to, under it.
    var contentBleeds: Edge.Set = []
    @ViewBuilder let media: Media
    @ViewBuilder let content: Content
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom

    var body: some View {
        let isOverMedia = Media.self != EmptyView.self
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(TemplateStageTaps(toggle: togglesChrome))
            .ignoresSafeArea(.container, edges: contentBleeds)
            .safeAreaInset(edge: .top, spacing: 0) {
                if Top.self != EmptyView.self {
                    top
                        .modifier(TemplateStageChrome(isShown: isChromeShown, edge: .top, isOverMedia: isOverMedia))
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if Bottom.self != EmptyView.self {
                    bottom
                        .modifier(
                            TemplateStageChrome(isShown: isChromeShown, edge: .bottom, isOverMedia: isOverMedia)
                        )
                }
            }
            .background {
                ZStack {
                    media
                    if let togglesChrome {
                        TemplateStageShowChrome(isChromeShown: isChromeShown, toggle: togglesChrome)
                    }
                }
                .ignoresSafeArea()
            }
    }
}

/// The content's whole area, even where it draws nothing, taking a tap that no part of it takes itself, where the
/// stage shows and hides its chrome: an ancestor's tap, so a participant's video, which takes no tap, passes it on, and
/// a button keeps its own.
private struct TemplateStageTaps: ViewModifier {
    let toggle: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        if let toggle {
            content
                .contentShape(Rectangle())
                .onTapGesture {
                    toggle()
                }
        } else {
            content
        }
    }
}

/// The stage's whole area, over its media and under its content and chrome: a tap where the hidden chrome was, or
/// where the bars leave room, shows or hides the chrome; and while it's hidden, it's "Show controls" to Voice Control
/// and Full Keyboard Access, which brings it back.
private struct TemplateStageShowChrome: View {
    let isChromeShown: Bool
    let toggle: @MainActor () -> Void

    var body: some View {
        let accessibility = TemplateStageLook.showChrome(isChromeShown: isChromeShown)
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                toggle()
            }
            .viewAccessibility(accessibility) { (_: TemplateStageLook.Action) in
                // Only while it's hidden: the button is there for nothing else.
                if !isChromeShown {
                    toggle()
                }
            }
    }
}

/// A bar of the stage's chrome: across the width, on the legibility scrim over media, faded out, out of reach of
/// taps and skipped by VoiceOver while hidden.
private struct TemplateStageChrome: ViewModifier {
    let isShown: Bool
    let edge: VerticalEdge
    let isOverMedia: Bool

    func body(content: Content) -> some View {
        scrimmed(content.frame(maxWidth: .infinity))
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .viewAccessibility(TemplateStageLook.chrome(isShown: isShown))
            .motion(.standard, value: isShown)
    }

    @ViewBuilder
    private func scrimmed(_ bar: some View) -> some View {
        if isOverMedia {
            bar.legibilityScrim(edge: edge)
        } else {
            bar
        }
    }
}

/// What VoiceOver, Voice Control and Full Keyboard Access get of the stage's chrome, and its words.
enum TemplateStageLook {
    /// What activating the stage's "Show controls" asks for.
    enum Action: Hashable, Sendable {
        /// Bring the hidden chrome back.
        case showChrome
    }

    /// A bar of the chrome: a group of its parts, read in order while shown, and skipped while hidden.
    static func chrome(isShown: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isShown, element: .container)
    }

    /// The stage's whole area, under its content and chrome, where the chrome can hide: while it's hidden, one button,
    /// "Show controls", that Voice Control and Full Keyboard Access reach, as they reach nothing in the hidden chrome,
    /// and that brings it back; skipped while the chrome shows.
    static func showChrome(isChromeShown: Bool) -> ViewAccessibility {
        ViewAccessibility(
            isHidden: isChromeShown,
            element: .ignoringParts,
            label: .words(.kit(showControlsWords)),
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Action.showChrome)
        )
    }

    /// "Show controls": the name of what brings a stage's hidden chrome back, such as a video call's controls, which
    /// Voice Control answers to and Full Keyboard Access moves to.
    static var showControlsWords: LocalizedStringResource {
        LocalizedStringResource(
            "template-stage.show-controls",
            defaultValue: "Show controls",
            bundle: #bundle,
            comment: """
                The name of a button covering a full-screen video, such as a video call's, while its controls are \
                hidden: activating it shows the controls again.
                """
        )
    }
}
