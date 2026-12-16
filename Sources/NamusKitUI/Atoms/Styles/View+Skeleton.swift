import SwiftUI

extension View {
    /// Shows this view as a placeholder while `isLoading`: its text and images drawn as blocks, as SwiftUI's
    /// `redacted(reason: .placeholder)` draws them, along with any ``SkeletonBlock`` in it, all pulsing gently
    /// together in the theme's motion.
    ///
    /// While loading, the view takes no taps, and VoiceOver reads it as one element, "Loading", rather than the
    /// placeholder's parts. It doesn't pulse where motion is reduced, by Reduce Motion or by the theme. When
    /// `isLoading` turns `false`, the view shows as it is, keeping its identity and state.
    ///
    /// ```swift
    /// ProductRow(product)
    ///     .skeleton(product.isPlaceholder)
    /// ```
    ///
    /// It writes nothing to the log: the view that loads the content writes its loads.
    ///
    /// Don't use it for content that may not arrive: once it's known there's none, or it failed, show that, such as
    /// with an ``EmptyState``.
    ///
    /// - Made of: SwiftUI's placeholder redaction, the theme's pulse, and one "Loading" element for VoiceOver.
    /// - Used by: ``LoadedImage``; the template frame, for a template's placeholders while its app gives it a phase
    ///   that's loading, in every template drawn in it: ``CallTemplate``, ``ConversationTemplate``,
    ///   ``DetailTemplate``, ``DiscoveryTemplate``, ``FormTemplate``, ``GridTemplate``, ``InfoTemplate``,
    ///   ``ListTemplate``, ``LockTemplate``, ``MediaSendTemplate``, ``OnboardingTemplate``, ``OutcomeTemplate``,
    ///   ``PlacePickerTemplate``, ``SearchTemplate``, ``SettingsTemplate``, ``ShareCodeTemplate``, ``SignInTemplate``
    ///   and ``StepFlowTemplate``; and an app's rows and cards while their content loads.
    public func skeleton(_ isLoading: Bool) -> some View {
        modifier(SkeletonModifier(isLoading: isLoading))
    }
}

/// A view shown as a placeholder: redacted, pulsing, out of reach of taps, and one "Loading" element to VoiceOver.
private struct SkeletonModifier: ViewModifier {
    let isLoading: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let pulse = isLoading ? theme.pulse : nil
        let accessibility = SkeletonAccessibility(isLoading: isLoading)
        let schedule = AnimationTimelineSchedule(
            minimumInterval: Theme.MotionStyle.frameInterval,
            paused: pulse == nil
        )
        TimelineView(schedule) { context in
            content
                .redacted(reason: isLoading ? .placeholder : [])
                .opacity(pulse?.opacity(at: context.date) ?? 1)
        }
        .allowsHitTesting(!isLoading)
        .viewAccessibility(accessibility.content)
        .overlay {
            if let loading = accessibility.loading {
                Color.clear
                    .viewAccessibility(loading)
            }
        }
    }
}
