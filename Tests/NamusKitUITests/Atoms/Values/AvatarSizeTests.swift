import SwiftUI
import Testing
@testable import NamusKitUI

/// An avatar's size: the named sizes and a fixed diameter, by the theme's density and the text size.
struct AvatarSizeTests {
    @Test("The sizes run from beside text to the top of a profile, and a custom diameter is fixed")
    func sizes() {
        let sizes: [Avatar.Size] = [.small, .medium, .large, .extraLarge]
        #expect(sizes.map { $0.diameter(density: .regular, textScale: 1) } == [28, 40, 56, 88])
        #expect(Avatar.Size.custom(diameter: 72).diameter(density: .compact, textScale: 3) == 72)
        #expect(Avatar.Size.custom(diameter: -4).diameter(density: .regular, textScale: 1) == 0)
    }

    @Test("A named size is its own; a custom diameter goes by the nearest named size, between them as well")
    func named() {
        for size in [Avatar.Size.small, .medium, .large, .extraLarge] {
            #expect(size.named == size)
        }
        #expect(Avatar.Size.custom(diameter: 20).named == .small, "below the smallest")
        #expect(Avatar.Size.custom(diameter: 33).named == .small, "nearer 28 than 40")
        #expect(Avatar.Size.custom(diameter: 35).named == .medium, "nearer 40 than 28")
        #expect(Avatar.Size.custom(diameter: 47).named == .medium, "nearer 40 than 56")
        #expect(Avatar.Size.custom(diameter: 49).named == .large, "nearer 56 than 40")
        #expect(Avatar.Size.custom(diameter: 71).named == .large, "nearer 56 than 88")
        #expect(Avatar.Size.custom(diameter: 73).named == .extraLarge, "nearer 88 than 56")
        #expect(Avatar.Size.custom(diameter: 200).named == .extraLarge, "above the largest")
        #expect(Avatar.Size.custom(diameter: -4).named == .small, "a negative diameter draws as nothing")
    }

    @Test("A named size follows the density, and grows with the text up to half as large again")
    func sizesFollowDensityAndText() {
        #expect(Avatar.Size.medium.diameter(density: .compact, textScale: 1) == 30)
        #expect(Avatar.Size.medium.diameter(density: .comfortable, textScale: 1) == 50)
        #expect(Avatar.Size.medium.diameter(density: .regular, textScale: 1.2) == 48)
        #expect(Avatar.Size.medium.diameter(density: .regular, textScale: 3) == 60)
        #expect(Avatar.Size.medium.diameter(density: .regular, textScale: 0.8) == 40)
    }
}
