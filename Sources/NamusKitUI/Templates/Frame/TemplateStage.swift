import SwiftUI

/// The templates' full-bleed stage: the app's media edge to edge, under the bars and the safe areas, the template's
/// content over it, and chrome pinned at the top and the bottom, inside the safe areas, which can fade away together.
///
/// The one owner of a screen drawn over media, such as a call over its video or a stack of cards: the content keeps
/// clear of the chrome, so a view snapped to a corner rests between them, unless the template lets it reach past the
/// chrome at some edges, as cards reach under their floating bar. Over media, the chrome's words lie on the theme's
/// legibility scrim, so they read on any picture; without media, it sits on the frame's background. Hidden chrome
/// fades in the theme's standard motion, takes no taps, and VoiceOver skips it; shown, each bar is a group VoiceOver
/// reads in order, the top bar first and the bottom bar last, unless the template has one bar read before the rest, as
/// a camera's controls are and a stream's header. A top bar taller than the room the bottom bar and the content's kept
/// height leave, as a voice call's header over its notices and two rows of controls at the largest text sizes, scrolls
/// in that room (``TemplateBarRoom``), so the bottom bar always shows whole.
///
/// Where the chrome can hide, the template gives the stage what it asks the chrome for, and the stage is the one owner
/// of what asks: a tap anywhere on the stage, to show or hide it: on the content, on a part of it with no tap of its
/// own, such as a participant's video, on nothing at all, and where the hidden chrome was; a part with a tap of its
/// own, such as a button, keeps it. While the chrome is hidden, one button over the media, "Show Controls", which
/// Voice Control and Full Keyboard Access reach, as they reach nothing in the hidden chrome, asks for it back without
/// a touch, so the template can keep it until the next touch.
struct TemplateStage<Media: View, Content: View, Top: View, Bottom: View>: View {
    /// Whether the chrome shows.
    var isChromeShown = true
    /// What the stage asks the template for, where the chrome can hide: a tap, to show or hide it, and "Show
    /// Controls", to bring it back; nil where it can't hide. Given or nil for the stage's life: the taps it takes are
    /// part of the stage's structure.
    var onChromeRequest: (@MainActor (TemplateStageLook.ChromeRequest) -> Void)?
    /// The edges the content reaches past the chrome to, under it.
    var contentBleeds: Edge.Set = []
    /// The least height the content keeps between the bars, such as a call's notices, which stay as the chrome hides:
    /// the top bar yields it too. 0, the default, for none.
    var contentKeeps: CGFloat = 0
    /// The bar VoiceOver reads before the rest of the screen, its media too: the bottom one for a camera's controls,
    /// the top one for a stream's header; nil, the default, for the top bar first and the bottom bar last, in the
    /// screen's order.
    var readsFirst: VerticalEdge?
    @ViewBuilder let media: Media
    @ViewBuilder let content: Content
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom
    /// How tall the stage was given and its bottom bar was last laid out: the room the top bar has. Not private, so
    /// the stage keeps its memberwise initializer; no template gives it.
    @State var heights = TemplateStageHeights()

    var body: some View {
        // The media told by what it holds, as a slot is, with no branch: the content and the chrome keep their state as
        // the media comes and goes, as a call's video does.
        SlotReader(media) { parts in
            stage(media: parts)
        }
    }

    /// The stage over `media`, the media's parts: the chrome on the scrim where there are any.
    private func stage(media: SubviewsCollection) -> some View {
        let isOverMedia = !media.isEmpty
        return content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(TemplateStageTaps(onRequest: onChromeRequest))
            .ignoresSafeArea(.container, edges: contentBleeds)
            .safeAreaInset(edge: .top, spacing: 0) {
                // The bar itself, not its parts, under the chrome, so the scrim's white words reach into it.
                TemplateSlot(top) { _ in
                    TemplateBarRoom(room: heights.topRoom(keeping: contentKeeps)) {
                        top
                    }
                    .modifier(
                        TemplateStageChrome(
                            isShown: isChromeShown,
                            edge: .top,
                            isOverMedia: isOverMedia,
                            readsFirst: readsFirst == .top
                        )
                    )
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TemplateSlot(bottom) { _ in
                    bottom
                        .modifier(
                            TemplateStageChrome(
                                isShown: isChromeShown,
                                edge: .bottom,
                                isOverMedia: isOverMedia,
                                readsFirst: readsFirst == .bottom
                            )
                        )
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            heights.bottom = height
                        }
                }
            }
            // The height the stage is given, not the height its bars draw: a frame bounded at both ends takes what it's
            // offered, so the room stays the screen's while a tall top bar overflows it, until the bar yields.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                heights.stage = height
            }
            .background {
                ZStack {
                    media
                    if let onChromeRequest {
                        TemplateStageShowChrome(isChromeShown: isChromeShown, onRequest: onChromeRequest)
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
    let onRequest: (@MainActor (TemplateStageLook.ChromeRequest) -> Void)?

    func body(content: Content) -> some View {
        if let onRequest {
            content
                .contentShape(Rectangle())
                .onTapGesture {
                    onRequest(.tap)
                }
        } else {
            content
        }
    }
}

/// The stage's whole area, over its media and under its content and chrome: a tap where the hidden chrome was, or
/// where the bars leave room, shows or hides the chrome; and while it's hidden, it's "Show Controls" to Voice Control
/// and Full Keyboard Access, which asks for it back.
private struct TemplateStageShowChrome: View {
    let isChromeShown: Bool
    let onRequest: @MainActor (TemplateStageLook.ChromeRequest) -> Void

    var body: some View {
        let accessibility = TemplateStageLook.showChrome(isChromeShown: isChromeShown)
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                onRequest(.tap)
            }
            .viewAccessibility(accessibility) { (request: TemplateStageLook.ChromeRequest) in
                // Only while it's hidden: the button is there for nothing else.
                if !isChromeShown {
                    onRequest(request)
                }
            }
    }
}

/// A bar of the stage's chrome: across the width, on the legibility scrim over media, faded out, out of reach of
/// taps and skipped by VoiceOver while hidden; read before the rest of the screen where it `readsFirst`.
private struct TemplateStageChrome: ViewModifier {
    let isShown: Bool
    let edge: VerticalEdge
    let isOverMedia: Bool
    var readsFirst = false

    func body(content: Content) -> some View {
        scrimmed(content.frame(maxWidth: .infinity))
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .viewAccessibility(TemplateStageLook.chrome(isShown: isShown, readsFirst: readsFirst))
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

/// How tall a stage was given and its bottom bar was last laid out, and so the room its top bar has.
struct TemplateStageHeights: Hashable {
    /// The height the stage is given, whatever its bars draw; 0 until it's laid out.
    var stage: CGFloat = 0
    /// The bottom bar's height; 0 where it has none.
    var bottom: CGFloat = 0

    /// The room the top bar has: what the bottom bar and the content's `kept` height leave of the stage, so the
    /// controls always show whole; nil until the stage is laid out.
    func topRoom(keeping kept: CGFloat) -> CGFloat? {
        stage > 0 ? max(stage - bottom - max(kept, 0), 0) : nil
    }
}

/// What the stage asks of its chrome, what VoiceOver, Voice Control and Full Keyboard Access get of it, and its words.
enum TemplateStageLook {
    /// What the stage asks the template for, where its chrome can hide.
    enum ChromeRequest: Hashable, Sendable {
        /// A tap on the stage: show the chrome where it's hidden, and hide it where it shows.
        case tap
        /// "Show Controls", activated without a touch, as Voice Control and Full Keyboard Access do: bring the hidden
        /// chrome back. Their people then move through it with no touch to start its wait again.
        case showControls
    }

    /// A bar of the chrome: a group of its parts, read in order while shown, and skipped while hidden; read before the
    /// rest of the screen where it `readsFirst`.
    static func chrome(isShown: Bool, readsFirst: Bool = false) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isShown, element: .container, sortPriority: readsFirst ? 1 : 0)
    }

    /// The stage's whole area, under its content and chrome, where the chrome can hide: while it's hidden, one button,
    /// "Show Controls", that Voice Control and Full Keyboard Access reach, as they reach nothing in the hidden chrome,
    /// and that brings it back; skipped while the chrome shows.
    static func showChrome(isChromeShown: Bool) -> ViewAccessibility {
        ViewAccessibility(
            isHidden: isChromeShown,
            element: .ignoringParts,
            label: .words(.kit(showControlsWords)),
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(ChromeRequest.showControls)
        )
    }

    /// "Show Controls": the name of what brings a stage's hidden chrome back, such as a video call's controls, which
    /// Voice Control answers to and Full Keyboard Access moves to.
    static var showControlsWords: LocalizedStringResource {
        LocalizedStringResource(
            "template-stage.show-controls",
            defaultValue: "Show Controls",
            bundle: #bundle,
            comment: """
                The name of a button covering a full-screen video, such as a video call's, while its controls are \
                hidden: activating it shows the controls again.
                """
        )
    }
}
