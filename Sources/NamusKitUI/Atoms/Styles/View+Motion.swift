import SwiftUI

extension View {
    /// Animates changes to `value` with `motion`, as the theme moves it, or with a short ease while Reduce Motion is
    /// on.
    ///
    /// Each ``Motion`` is timed by the theme's ``Theme/MotionStyle``: ``Motion/quick`` for small changes such as a
    /// selection, ``Motion/standard`` for most, ``Motion/emphasized`` for one that should be noticed.
    ///
    /// ```swift
    /// Panel(isExpanded: isExpanded)
    ///     .motion(.standard, value: isExpanded)
    /// ```
    ///
    /// It only times how the view changes, so VoiceOver reads the view as it is, and it writes nothing to the log: the
    /// change it animates is the app's to write. Don't use it to make a view come or go: an ease doesn't stop a slide
    /// for people who turned motion down, so give the view ``SwiftUI/View/motionTransition(_:)``.
    ///
    /// - Made of: the theme's animation for the motion, reduced when motion is reduced.
    /// - Used by: ``CallControls``, ``MediaGrid``, ``MediaViewer``, ``ParticipantGrid``, ``RatingPicker``,
    ///   ``BidPanel``'s highest bid as it changes,
    ///   ``SearchField``'s prompts as they take turns,
    ///   ``TabStrip``'s line as it slides to the chosen tab,
    ///   ``RailSplit``'s chips, as a tab strip's,
    ///   ``StoryViewer`` as it moves between people,
    ///   ``SendButton``, ``ShutterButton``, ``StatusTimeline``, `concealed(_:label:)`,
    ///   `selectableRow(isSelecting:isSelected:)`, ``SignInTemplate`` and ``StepFlowTemplate`` as their steps change,
    ///   the templates' full-bleed stage, which ``CallTemplate``, ``CameraTemplate``, ``DiscoveryTemplate``,
    ///   ``LiveStreamTemplate`` and ``MediaSendTemplate`` are drawn on, as its chrome fades where a template hides it,
    ///   as a video call's does, ``ConversationTemplate`` as
    ///   its jump button comes and goes, ``PlacePickerTemplate`` as its panel grows for a search, and an app's own
    ///   changes.
    ///   The templates' screen, as the top bar's folding parts fold and the held bottom bar comes in, which
    ///   ``CategoryBrowserTemplate``, ``DetailTemplate``, ``FormTemplate``, ``GridTemplate``, ``InfoTemplate``,
    ///   ``ListTemplate``, ``LockTemplate``, ``OnboardingTemplate``, ``OutcomeTemplate``, ``PagedFeedTemplate``,
    ///   ``SearchTemplate``, ``SettingsTemplate``, ``ShareCodeTemplate`` and ``TabbedTemplate`` are drawn on too.
    public func motion<Value: Equatable>(_ motion: Motion, value: Value) -> some View {
        modifier(MotionModifier(motion: motion, value: value))
    }

    /// Inserts and removes this view with `transition`, or with a fade while Reduce Motion is on or the theme's
    /// motion is reduced, so it doesn't slide, push or zoom for people who turned motion down.
    ///
    /// ```swift
    /// if isShowingDetails {
    ///     Details()
    ///         .motionTransition(.move(edge: .trailing))
    /// }
    /// ```
    ///
    /// It only moves the view in and out, so VoiceOver reads the view as it is, and it writes nothing to the log: the
    /// change that shows or hides the view is the app's to write. Don't use it for a change to a view that stays: that
    /// takes ``SwiftUI/View/motion(_:value:)``.
    ///
    /// - Made of: the transition given, or an opacity fade where motion is reduced.
    /// - Used by: ``CallControls``,
    ///   ``Badge``'s count as it comes and goes,
    ///   ``SearchField``'s prompts as they take turns,
    ///   ``CelebrationOverlay``, ``JumpButton``, ``MediaViewer``, ``ReactionPicker``, ``TypingIndicator``,
    ///   ``MediaGrid``'s checkboxes,
    ///   ``StoryViewer``'s people, each sliding in from the way it went,
    ///   `completionList(isPresented:items:edge:onChoose:row:)`,
    ///   `concealed(_:label:)`, `selectableRow(isSelecting:isSelected:)`, `toast(item:edge:duration:content:)`,
    ///   ``ConversationTemplate``'s jump button, ``SignInTemplate``'s and ``StepFlowTemplate``'s steps,
    ///   ``DisclosureRowStyle``'s content, ``ChoiceGroup``'s content under a chosen row, and an app's views that come
    ///   and go.
    ///   The templates' screen, as the held bottom bar comes in, which ``CallTemplate``, ``CameraTemplate``,
    ///   ``CategoryBrowserTemplate``, ``DetailTemplate``, ``DiscoveryTemplate``, ``FormTemplate``, ``GridTemplate``,
    ///   ``InfoTemplate``, ``ListTemplate``, ``LiveStreamTemplate``, ``LockTemplate``, ``MediaSendTemplate``,
    ///   ``OnboardingTemplate``, ``OutcomeTemplate``, ``PagedFeedTemplate``, ``PlacePickerTemplate``,
    ///   ``SearchTemplate``, ``SettingsTemplate``, ``ShareCodeTemplate`` and ``TabbedTemplate`` are drawn on.
    public func motionTransition(_ transition: some Transition) -> some View {
        modifier(MotionTransitionModifier(transition: AnyTransition(transition)))
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let motion: Motion
    let value: Value

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.animation(theme.motion.animation(motion), value: value)
    }
}

private struct MotionTransitionModifier: ViewModifier {
    let transition: AnyTransition

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.transition(theme.motion.fadesTransitions ? .opacity : transition)
    }
}
