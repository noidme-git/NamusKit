import SwiftUI

/// How a ``Banner`` sits on its screen: a card in its tone among the content, or a bar across the screen under the
/// navigation bar.
public enum BannerStyle: Sendable, Hashable, CaseIterable {
    /// A card in the tone's quiet colours, with the theme's medium corners, among the screen's content. The default.
    case card
    /// The screen's full width, with no corners, on the theme's ``SurfaceRole/bar`` surface, docked under the
    /// navigation bar: for something about the whole screen, such as "You're offline".
    case bar

    /// The surface a banner in `tone` is drawn on: the card in the tone, or the bar, which keeps the theme's own
    /// colours so the words read on it, the tone showing in the symbol, the actions and the close button.
    func surface(tone: Tone) -> SurfaceRequest {
        switch self {
        case .card: SurfaceRequest(role: .card, tint: tone)
        case .bar: SurfaceRequest(role: .bar)
        }
    }

    /// The banner's shape, from `corners`: rounded by their medium radius as a card, square as a bar.
    func shape(corners: Theme.Corners) -> SurfaceShape {
        switch self {
        case .card: .roundedRectangle(radius: corners.medium)
        case .bar: .rectangle
        }
    }
}

extension EnvironmentValues {
    /// How the banners below sit on their screen: as cards, unless `.bannerStyle(_:)` says otherwise.
    @Entry var bannerStyle = BannerStyle.card
}

extension View {
    /// Sets how the banners in this view sit on their screen: as a card in their tone, the default, or as a bar across
    /// the screen under the navigation bar.
    ///
    /// ```swift
    /// Banner("Waiting for network", systemImage: "wifi.exclamationmark", tone: .warning)
    ///     .bannerStyle(.bar)
    /// ```
    ///
    /// It changes only the banner's surface and shape: what VoiceOver reads, what the banner writes to the log and when
    /// it announces itself stay the same. It writes nothing itself.
    ///
    /// Don't use the bar style for a banner among a list's content: a bar belongs at the screen's edge, in its top safe
    /// area inset, where it stays as the content scrolls.
    ///
    /// - Made of: an environment value the banners below read.
    /// - Used by: the template frame's offline bar and the banners it pins under it, in ``CallTemplate``,
    ///   ``ConversationTemplate``, which pins an app's banners there, ``DetailTemplate``, ``DiscoveryTemplate``,
    ///   ``FormTemplate``, ``GridTemplate``, ``InfoTemplate``, ``ListTemplate``, ``LockTemplate``,
    ///   ``MediaSendTemplate``, ``OnboardingTemplate``, ``OutcomeTemplate``, ``PlacePickerTemplate``,
    ///   ``SearchTemplate``, ``SettingsTemplate``, ``ShareCodeTemplate``, ``SignInTemplate`` and ``StepFlowTemplate``,
    ///   and an app's screens with a banner about the whole screen, such as "You're offline".
    ///
    /// - Parameter style: How the banners sit on their screen.
    public func bannerStyle(_ style: BannerStyle) -> some View {
        environment(\.bannerStyle, style)
    }
}

#Preview("Banner styles") {
    ThemesPreview {
        VStack {
            Banner(String("Waiting for network"), systemImage: "wifi.exclamationmark", tone: .warning)
            Banner(String("Waiting for network"), systemImage: "wifi.exclamationmark", tone: .warning)
                .bannerStyle(.bar)
        }
    }
}
