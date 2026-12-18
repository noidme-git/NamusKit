import SwiftUI

/// One button of a swipe action bar: a floating icon button in its kind's tone, its count at its corner, the ring of a
/// timed effect round it, playing its kind's haptic on each tap.
struct SwipeActionButton: View {
    let action: SwipeActionBar.Action
    let tokens: SwipeActionBarTokens
    let tap: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .body) private var textScale
    @State private var taps = 0

    var body: some View {
        let kind = action.kind
        let tone = SwipeActionBarLook.tone(of: kind) ?? .accent
        let size = SwipeActionBarLook.controlSize(of: kind, tokens: tokens)
        // The button's width as IconButton works it out here, with the same text scale, so the ring rings it.
        let button = IconButtonMetrics(theme.components.iconButton, size: size, in: theme, textScale: textScale)
        let ring = action.effectProgress.map { _ in
            SwipeActionBarLook.ringSide(around: button, tokens: tokens, in: theme)
        }
        IconButton(
            title: SwipeActionBarLook.title(of: kind),
            systemImage: SwipeActionBarLook.symbol(of: kind),
            style: .floating(tint: SwipeActionBarLook.tone(of: kind)),
            role: nil
        ) {
            taps += 1
            tap()
        }
        .controlSize(size)
        .haptic(SwipeActionBarLook.haptic(of: kind), trigger: taps)
        .disabled(!action.isEnabled)
        .overlay {
            if let progress = action.effectProgress, let ring {
                ProgressView(value: TrackLook.share(progress))
                    .progressViewStyle(RingProgressViewStyle(tone: tone, side: ring))
                    .viewAccessibility(.hidden)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let quota = action.quota {
                // A mark on the button, never a target of its own: a tap on it is the button's.
                SwipeActionQuotaBadge(quota: quota, tone: tone)
                    .viewAccessibility(.hidden)
                    .allowsHitTesting(false)
            }
        }
        // While the ring shows, the button takes its room, so the bar's check that its row fits counts it.
        .padding(SwipeActionBarLook.ringRoom(ring: ring, button: button))
        .viewAccessibility(
            SwipeActionBarLook.buttonAccessibility(quota: action.quota, effectProgress: action.effectProgress)
        )
    }
}
