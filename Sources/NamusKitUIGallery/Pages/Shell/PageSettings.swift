import NamusKitUI
import SwiftUI

/// How the shell draws its page: a built-in theme family, light or dark, and the settings people change on their phone
/// that every page must answer: Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color, the
/// largest text size and a language read right to left.
///
/// Every setting applies at once when it changes, with no transition.
struct PageSettings: Hashable, Sendable {
    /// The built-in family the page is drawn in.
    var family = Theme.Family.glass
    /// Light or dark.
    var colorScheme = ColorScheme.light
    /// Whether Increase Contrast is on.
    var increasesContrast = false
    /// Whether Reduce Transparency is on.
    var reducesTransparency = false
    /// Whether Reduce Motion is on.
    var reducesMotion = false
    /// Whether Differentiate Without Color is on.
    var differentiatesWithoutColor = false
    /// Whether text is at the largest accessibility size.
    var usesLargestText = false
    /// Whether the page is laid out right to left, as in Arabic, Hebrew and Urdu.
    var isRightToLeft = false

    /// The direction the page is laid out in.
    var layoutDirection: LayoutDirection {
        isRightToLeft ? .rightToLeft : .leftToRight
    }

    /// The accessibility settings forced on below the shell, read by the theme as it reads the system's.
    var forced: ForcedAccessibility {
        var forced: ForcedAccessibility = []
        if increasesContrast {
            forced.insert(.increasesContrast)
        }
        if reducesTransparency {
            forced.insert(.reducesTransparency)
        }
        if reducesMotion {
            forced.insert(.reducesMotion)
        }
        if differentiatesWithoutColor {
            forced.insert(.differentiatesWithoutColor)
        }
        return forced
    }

    /// The text sizes the page may take: only the largest while it's chosen, and otherwise every size, so the size
    /// the system or the preview gives holds.
    var textSizes: ClosedRange<DynamicTypeSize> {
        let largest = DynamicTypeSize.accessibility5
        return usesLargestText ? largest ... largest : DynamicTypeSize.xSmall ... largest
    }

    /// What the log may say about how the page is drawn: the theme chosen, its family and appearance. Never the
    /// accessibility settings, which can say something about a person's health.
    var themeChoice: PageThemeChoice {
        PageThemeChoice(family: family, colorScheme: colorScheme)
    }
}

/// The theme chosen for a page, the part of its settings its log writes: the built-in family, light or dark.
struct PageThemeChoice: Hashable, Sendable {
    /// The built-in family.
    let family: Theme.Family
    /// Light or dark.
    let colorScheme: ColorScheme
}

extension View {
    /// Draws the views below as `settings` says: in its theme and appearance, with its accessibility settings forced
    /// on, at its text sizes and in its direction.
    func pageSettings(_ settings: PageSettings) -> some View {
        self
            .forcingAccessibility(settings.forced)
            .dynamicTypeSize(settings.textSizes)
            .environment(\.layoutDirection, settings.layoutDirection)
            .environment(\.colorScheme, settings.colorScheme)
            .theme(settings.family.theme)
    }
}
