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
struct TemplateStage<Media: View, Content: View, Top: View, Bottom: View>: View {
    /// Whether the chrome shows.
    var isChromeShown = true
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
                media
                    .ignoresSafeArea()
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

/// What VoiceOver reads of the stage's chrome.
enum TemplateStageLook {
    /// A bar of the chrome: a group of its parts, read in order while shown, and skipped while hidden.
    static func chrome(isShown: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isShown, element: .container)
    }
}
