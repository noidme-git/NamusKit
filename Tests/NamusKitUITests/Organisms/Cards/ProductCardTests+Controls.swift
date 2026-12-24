import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A product card's controls around its one button: the plus button's room as the text grows, its photo's Try Again,
/// the heart's word and the haptic an add plays.
extension ProductCardTests {
    /// The card kept a fixed 44-point room for its plus button, which grows with the text to twice its width: past
    /// the room from the first accessibility size, over the price and the stock.
    @Test("The plus button's room is the button's own width as the text grows, and never less than its taps")
    func addRoom() {
        let theme = ResolvedTheme(theme: Theme(density: .regular), settings: .standard)
        for textScale: CGFloat in [1, 1.35, 2, 3] {
            let metrics = ProductCardMetrics(ProductCardTokens(), in: theme, textScale: textScale)
            let button = IconButtonMetrics(
                theme.components.iconButton,
                size: ProductCardLook.addButtonSize,
                in: theme,
                textScale: textScale
            )
            #expect(metrics.addRoom >= button.diameter, "\(textScale)")
            #expect(metrics.addRoom >= HitArea.minimumSize, "\(textScale)")
        }
        let grown = ProductCardMetrics(ProductCardTokens(), in: theme, textScale: 2)
        #expect(grown.addRoom == 60, "the small button at twice the text size")
        #expect(grown.trailingRoom(showsSave: true, canAdd: true) == 60)
        #expect(grown.trailingRoom(showsSave: true, canAdd: false) == HitArea.minimumSize, "the heart's taps alone")
        #expect(grown.trailingRoom(showsSave: false, canAdd: false) == 0)
    }

    /// A photo that failed drew its retry button inside the card's button, a button in a button.
    @Test("A photo that fails is a placeholder in the card's one button, whose Try Again loads it again")
    func failedPhoto() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        let drawn = DrawnAccessibility(Self.card().imageLoader(loader).log(log.log))
        let failed = ProductCardLook.accessibility(
            offers: [.save, .add, .explain],
            isSaved: false,
            photo: LoadedImageReading(.failed, of: Self.shirt.image, hasLoader: true)
        )
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the card offers to load the photo again")
        let names = AccessibilityWords(failed).actionNames
        #expect(names == ["Save", "Why am I seeing this ad?", "Try Again"])
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "the card's button keeps every tap")
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the photo again")
        #expect(log.written.filter { $0.level == .info } == [Written(.info, "retryTapped")])
    }

    /// "Save" was one word for the heart and for saving an edited message, so no language could say them apart.
    @Test("The heart's Save is the card's own word, keyed apart from the message editor's")
    func saveIsTheCards() {
        #expect(ProductCardLook.name(of: .save).key == "product-card.save")
        #expect(String(localized: ProductCardLook.name(of: .save)) == "Save")
        #expect(KitWords.save.key != ProductCardLook.name(of: .save).key)
    }

    /// Adding from the card played nothing, though the haptic doc asks a control to mark what an action did.
    @Test("An add that ran is marked with the theme's success haptic; nothing else the card does is")
    func addHaptic() {
        let events = ProductCardEvents(log: ComponentLog().log)
        let isSaved = HeldValue(false)
        #expect(ProductCardLook.perform(.add, from: .control, with: .init(onAdd: {}), events: events) == .success)
        #expect(ProductCardLook.perform(.add, from: .menu, with: .init(), events: events) == nil, "nothing was added")
        let saving = ProductCardLook.Handlers(isSaved: isSaved.binding)
        #expect(ProductCardLook.perform(.save, from: .menu, with: saving, events: events) == nil)
        #expect(ProductCardLook.perform(.explain, from: .menu, with: .init(onExplain: {}), events: events) == nil)
        #expect(ProductCardLook.perform(.retry, from: .accessibility, with: .init(onRetry: {}), events: events) == nil)
    }
}
