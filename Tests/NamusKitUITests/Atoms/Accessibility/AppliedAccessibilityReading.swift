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
/// an action of its own, how many actions it offers by name, whether it's adjustable, its tap area and whether a long
/// press shows it large.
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
    let isAdjustable: Bool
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
        isAdjustable = accessibility.adjustment != nil
        minimumHitSide = accessibility.minimumHitSide
        showsLargeContentViewer = accessibility.showsLargeContentViewer
    }

    var description: String {
        """
        hidden=\(isHidden) element=\(element) label=\(label) value=\(hasValue) hint=\(hasHint) \
        traits=\(String(describing: traits)) activation=\(hasActivation) actions=\(actionCount) \
        adjustable=\(isAdjustable) \
        hitSide=\(minimumHitSide.map { "\($0)" } ?? "none") largeContent=\(showsLargeContentViewer)
        """
    }
}

/// The words a ``ViewAccessibility`` gives VoiceOver and Voice Control, resolved in English: its label, value and hint,
/// the name of each action it offers, and the names Voice Control answers to. A drawn component is checked against
/// these as well as its ``AccessibilityStructure``, so one that read another state's words, or renamed its actions,
/// fails, not only one that changed its shape. A label the view keeps as its own (``ViewAccessibility/Label/own``)
/// has no words here: SwiftUI reads it from what's drawn.
struct AccessibilityWords: Equatable, CustomStringConvertible {
    let label: String?
    let value: String?
    let hint: String?
    let actionNames: [String?]
    let inputLabels: [String?]

    /// The words of `accessibility`, in English.
    @MainActor
    init(_ accessibility: ViewAccessibility) {
        label = accessibility.label.words?.spokenEnglish
        value = accessibility.value?.spokenEnglish
        hint = accessibility.hint?.spokenEnglish
        actionNames = accessibility.actions.map(\.name.spokenEnglish)
        inputLabels = accessibility.inputLabels.map(\.spokenEnglish)
    }

    var description: String {
        """
        label=\(label ?? "-") value=\(value ?? "-") hint=\(hint ?? "-") actions=\(actionNames.map { $0 ?? "-" }) \
        inputLabels=\(inputLabels.map { $0 ?? "-" })
        """
    }
}

extension ViewAccessibility.Words {
    /// The words as VoiceOver hears them in English: the kit's words, characters and formatted values as their
    /// string, and words given as a `Text` resolved through ``SwiftUI/Text/spokenWords``.
    @MainActor
    var spokenEnglish: String? {
        if case .given(let text) = self {
            text.spokenWords
        } else {
            english
        }
    }
}
