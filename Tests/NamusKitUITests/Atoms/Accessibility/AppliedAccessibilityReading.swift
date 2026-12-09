import SwiftUI
@testable import NamusKitUI

/// What the kit's views in a view apply through `viewAccessibility(_:)`, read off the view as it's drawn, through
/// ``AppliedAccessibility``: so a test checks what a real component gives VoiceOver and touch, not a value it built.
@MainActor
enum AppliedAccessibilityReading {
    /// Every value `view`'s views applied when drawn under `theme`, inner views first.
    static func values(in view: some View, theme: Theme = .glass) -> [ViewAccessibility] {
        let recording = Recording()
        let renderer = ImageRenderer(
            content: view
                .theme(theme)
                .overlayPreferenceValue(AppliedAccessibility.self) { values -> Color in
                    recording.values = values
                    return Color.clear
                }
        )
        _ = renderer.cgImage
        return recording.values
    }

    /// Where the drawing leaves the values it read.
    private final class Recording {
        var values: [ViewAccessibility] = []
    }
}

/// What a ``ViewAccessibility`` gives VoiceOver and touch besides its words: whether it's skipped, how its parts make
/// up elements, where its label comes from, whether it has a value and a hint, its traits, whether activating it runs
/// an action of its own, how many actions it offers by name, its tap area and whether a long press shows it large.
/// Each component's own tests check its words and actions; this is what a drawn component is checked against, since
/// the words of a countdown or a timestamp change with the moment it's drawn.
struct AccessibilityStructure: Equatable, CustomStringConvertible {
    /// Where a label comes from.
    enum LabelSource: Equatable {
        case own
        case words
        case configuration
    }

    let isHidden: Bool
    let element: ViewAccessibility.Element
    let label: LabelSource
    let hasValue: Bool
    let hasHint: Bool
    let traits: AccessibilityTraits
    let hasActivation: Bool
    let actionCount: Int
    let minimumHitSide: CGFloat?
    let showsLargeContentViewer: Bool

    /// The structure of `accessibility`.
    init(_ accessibility: ViewAccessibility) {
        isHidden = accessibility.isHidden
        element = accessibility.element
        label = switch accessibility.label {
        case .own: .own
        case .words: .words
        case .configuration: .configuration
        }
        hasValue = accessibility.value != nil
        hasHint = accessibility.hint != nil
        traits = accessibility.traits
        hasActivation = accessibility.activation != nil
        actionCount = accessibility.actions.count
        minimumHitSide = accessibility.minimumHitSide
        showsLargeContentViewer = accessibility.showsLargeContentViewer
    }

    var description: String {
        """
        hidden=\(isHidden) element=\(element) label=\(label) value=\(hasValue) hint=\(hasHint) \
        traits=\(String(describing: traits)) activation=\(hasActivation) actions=\(actionCount) \
        hitSide=\(minimumHitSide.map { "\($0)" } ?? "none") largeContent=\(showsLargeContentViewer)
        """
    }
}
