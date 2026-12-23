import SwiftUI

/// The least contrast a foreground needs against its background, as a WCAG 2.2 ratio.
///
/// The named requirements are WCAG's success criteria: ``text`` and ``largeText`` are 1.4.3 (level AA),
/// ``nonText`` is 1.4.11 (AA), and the enhanced ones are 1.4.6 (AAA). Any other ratio from 1 to 21, the range of
/// contrast ratios, can be written as a literal:
///
/// ```swift
/// let requirement: ContrastRequirement = 5.0
/// let reads = requirement.isMet(by: caption.contrastRatio(with: surface))
/// ```
public struct ContrastRequirement: Sendable, Hashable, Comparable, ExpressibleByFloatLiteral, CustomStringConvertible {
    /// The smallest contrast ratio that meets the requirement.
    public let minimumRatio: Double

    /// Creates a requirement for a contrast ratio of at least `minimumRatio`.
    ///
    /// - Precondition: `minimumRatio` is from 1 (no contrast) to 21 (black on white). Any other number, infinity or
    ///   not-a-number is a programming error.
    public init(minimumRatio: Double) {
        precondition((1...21).contains(minimumRatio), "A contrast ratio is from 1 to 21, not \(minimumRatio)")
        self.minimumRatio = minimumRatio
    }

    /// Creates a requirement from a ratio written as a literal, such as `4.5`.
    public init(floatLiteral value: Double) {
        self.init(minimumRatio: value)
    }

    /// Text and images of text: 4.5:1 (WCAG 1.4.3, AA).
    public static let text: ContrastRequirement = 4.5

    /// Large text, at least 18 points, or 14 points bold: 3:1 (WCAG 1.4.3, AA).
    public static let largeText: ContrastRequirement = 3.0

    /// Icons, focus rings and the parts of a control people need to see to use it: 3:1 (WCAG 1.4.11, AA).
    public static let nonText: ContrastRequirement = 3.0

    /// Text, enhanced: 7:1 (WCAG 1.4.6, AAA). Palettes meet it when Increase Contrast is on.
    public static let enhancedText: ContrastRequirement = 7.0

    /// Large text, enhanced: 4.5:1 (WCAG 1.4.6, AAA).
    public static let enhancedLargeText: ContrastRequirement = 4.5

    /// Whether a contrast ratio meets this requirement.
    public func isMet(by ratio: Double) -> Bool {
        ratio >= minimumRatio
    }

    /// The requirement as WCAG writes it, such as `4.5:1` or `7:1`.
    public var description: String {
        (Int(exactly: minimumRatio).map(String.init) ?? String(minimumRatio)) + ":1"
    }

    /// Orders requirements from the least demanding to the most.
    public static func < (lhs: ContrastRequirement, rhs: ContrastRequirement) -> Bool {
        lhs.minimumRatio < rhs.minimumRatio
    }
}

extension ContrastRequirement {
    /// What text needs at `contrast`: ``text``, 4.5:1, or ``enhancedText``, 7:1, with Increase Contrast. The one
    /// place the kit raises text for Increase Contrast: a palette's appearance and the settings a theme is resolved
    /// for both read it.
    static func text(at contrast: ColorSchemeContrast) -> ContrastRequirement {
        contrast == .increased ? .enhancedText : .text
    }

    /// What text needs in `appearance`, at its contrast (``text(at:)``).
    static func text(in appearance: Appearance) -> ContrastRequirement {
        text(at: appearance.contrast)
    }

    /// What marks that aren't words and the edges of controls need in `appearance`: ``nonText``, 3:1, or
    /// ``enhancedLargeText``, 4.5:1, with Increase Contrast. The one place the kit raises them for Increase Contrast.
    static func nonText(in appearance: Appearance) -> ContrastRequirement {
        appearance.isIncreasedContrast ? .enhancedLargeText : .nonText
    }
}
