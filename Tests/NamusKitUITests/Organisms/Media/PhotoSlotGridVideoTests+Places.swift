import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A grid of photos and videos at its last place, and which of them is the main one.
extension PhotoSlotGridVideoTests {
    /// A slot for each kind with one place left drew one slot more than the most: a grid of six in rows of three grew
    /// a third row at five, which went again as the sixth landed.
    @Test("With one place left for photos and videos, one slot adds either from its menu: never more slots than places")
    func onePlaceLeft() {
        let slots = Look.slots(count: 5, maximum: 6, adding: [.photo, .video])
        #expect(slots == [.photo(0), .photo(1), .photo(2), .photo(3), .photo(4), .add([.photo, .video])])
        #expect(Look.addSlots(in: slots) == [[.photo, .video]])
        #expect(Look.addSymbol([.photo, .video]) == Look.addSymbol(.photo), "the plus that adds")
        #expect(Look.addSymbol([.video]) == Look.addSymbol(.video))
        for count in 0...6 {
            #expect(Look.slots(count: count, maximum: 6, adding: [.photo, .video]).count == 6, "\(count) of 6")
        }
    }

    @Test("VoiceOver reads the slot that adds either as both kinds' words; Voice Control answers to either")
    func eitherReading() throws {
        let either = Look.addAccessibility([.photo, .video], isRequired: false, placesLeft: 1)
        #expect(either.label.words?.spokenEnglish == "Add Photo, Add video")
        #expect(either.inputLabels.map(\.spokenEnglish) == ["Add Photo", "Add video"])
        let required = Look.addAccessibility([.photo, .video], isRequired: true, placesLeft: 1)
        #expect(required.label.words?.spokenEnglish == "Add Photo, Add video, required")
        #expect(Look.addAccessibility([.photo], isRequired: false, placesLeft: 1).inputLabels.isEmpty, "one kind")
        let five = Array(repeating: Self.items[0], count: 4) + [Self.items[1]]
        let drawn = AppliedAccessibilityReading.values(
            in: PhotoSlotGrid(
                .constant(five.enumerated().map { index, item in
                    var item = item
                    item.id = "item-\(index)"
                    return item
                }),
                maximum: 6,
                accepts: [.photo, .video],
                onAdd: { _ in },
                onRetry: { _ in }
            )
            .frame(width: Self.width)
        )
        #expect(drawn.contains(either))
        #expect(!drawn.contains(Look.addAccessibility([.photo], isRequired: false, placesLeft: 1)))
        #expect(!drawn.contains(Look.addAccessibility([.video], isRequired: false, placesLeft: 1)))
    }

    @Test("Only a photo is the main one: a video never offers Make Main Photo, and a video first wears no Main")
    func mainIsAPhoto() {
        let photoFirst = Self.items
        let videoFirst = [Self.items[1], Self.items[0]]
        #expect(!Look.actions(at: 1, in: photoFirst, marksMain: true, offersConcealing: false).contains(.makeMain))
        #expect(Look.actions(at: 1, in: videoFirst, marksMain: true, offersConcealing: false).contains(.makeMain))
        #expect(Look.isMain(at: 0, in: photoFirst, marksMain: true))
        #expect(!Look.isMain(at: 0, in: videoFirst, marksMain: true), "a video first is no main photo")
        #expect(!Look.isMain(at: 0, in: photoFirst, marksMain: false))
        #expect(!Look.isMain(at: 1, in: photoFirst, marksMain: true))
        let drawn = AppliedAccessibilityReading.values(in: Self.grid(videoFirst))
        let video = Look.photoAccessibility(
            index: 0,
            count: 2,
            photo: videoFirst[0],
            isMain: false,
            actions: Look.actions(at: 0, in: videoFirst, marksMain: true, offersConcealing: false)
        )
        #expect(drawn.contains(video), "read with no Main")
    }
}
