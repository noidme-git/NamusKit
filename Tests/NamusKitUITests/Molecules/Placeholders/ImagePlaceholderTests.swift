import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct ImagePlaceholderTests {
    @Test("Each reason has a symbol of its own: a photo, a photo that failed, a lock")
    func symbols() {
        #expect(ImagePlaceholder.Reason.empty.systemImage == "photo")
        #expect(ImagePlaceholder.Reason.failed.systemImage == "photo.badge.exclamationmark")
        #expect(ImagePlaceholder.Reason.concealed.systemImage == "lock.fill")
        #expect(ImagePlaceholder.Reason.concealed.systemImage == ConcealedLook.symbol)
        let symbols = ImagePlaceholder.Reason.allCases.map(\.systemImage)
        #expect(Set(symbols).count == symbols.count)
    }

    @Test("VoiceOver hears why a failed or hidden image doesn't show; an empty one only stands for its image")
    func spokenState() {
        #expect(ImagePlaceholder.Reason.empty.spokenState == nil)
        #expect(ImagePlaceholder.Reason.failed.spokenState != nil)
        #expect(ImagePlaceholder.Reason.concealed.spokenState != nil)
        #expect(ImagePlaceholder.Reason.failed.spokenState != ImagePlaceholder.Reason.concealed.spokenState)
    }

    @Test("Only an empty placeholder without a label is decoration; a failed or hidden one is read, label or not")
    func decorative() {
        #expect(ImagePlaceholder.Reason.empty.isDecorative(hasLabel: false))
        #expect(!ImagePlaceholder.Reason.empty.isDecorative(hasLabel: true))
        for reason in [ImagePlaceholder.Reason.failed, .concealed] {
            #expect(!reason.isDecorative(hasLabel: false))
            #expect(!reason.isDecorative(hasLabel: true))
        }
    }

    @Test("Its symbol grows with Dynamic Type from the size of title type")
    func symbolSize() {
        #expect(ImagePlaceholderMetrics.largestSymbolSide(textScale: 1) == Typography.pointSize(of: .title2))
        #expect(ImagePlaceholderMetrics.largestSymbolSide(textScale: 2) == 2 * Typography.pointSize(of: .title2))
    }

    @Test("Its symbol shows on the card surface it's drawn on, in every theme and appearance",
          arguments: Theme.Family.allCases)
    func symbolShows(family: Theme.Family) {
        for appearance in Appearance.allCases {
            let palette = family.theme.palette(for: appearance)
            let look = SurfaceLook(SurfaceRequest(role: .card), in: family.theme, appearance: appearance)
            // A clear card shows the screen's background through it.
            let background: SRGBColor = if case .color(let fill)? = look.fill { fill } else { palette.background }
            let requirement: ContrastRequirement = appearance.isIncreasedContrast ? .enhancedLargeText : .nonText
            let ratio = palette.icon.contrastRatio(with: background)
            #expect(requirement.isMet(by: ratio), "\(family), \(appearance): \(ratio)")
        }
    }
}

@MainActor
struct ImagePlaceholderAccessibilityTests {
    @Test("VoiceOver reads a placeholder as the image it stands for: its label, then why it doesn't show")
    func labelled() {
        let label = Text(verbatim: "Blue cotton shirt")
        let failed = ImagePlaceholder.Reason.failed.accessibility(label: label)
        #expect(failed.label == .words(.given(label)))
        #expect(failed.englishValue == "Couldn't load")
        #expect(failed.traits == .isImage)
        #expect(failed.element == .ignoringParts)
        #expect(ImagePlaceholder.Reason.concealed.accessibility(label: label).englishValue == "Hidden")
        let empty = ImagePlaceholder.Reason.empty.accessibility(label: label)
        #expect(empty.label == .words(.given(label)))
        #expect(empty.value == nil)
        #expect(!empty.isHidden)
    }

    @Test("Without a label, a failed or hidden placeholder still says why, and an empty one is skipped")
    func unlabelled() {
        #expect(ImagePlaceholder.Reason.empty.accessibility(label: nil).isHidden)
        let failed = ImagePlaceholder.Reason.failed.accessibility(label: nil)
        #expect(!failed.isHidden)
        #expect(failed.label == .own)
        #expect(failed.englishValue == "Couldn't load")
    }
}
