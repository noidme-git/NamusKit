import SwiftUI
import Testing
@testable import NamusKitUI

struct ProfileSummaryTests {
    @Test("Two concealed photos with different identifiers are two photos")
    func concealedPhotosAreDistinct() {
        let first = ProfileSummary.Photo.concealed(id: "first", preview: nil)
        let second = ProfileSummary.Photo.concealed(id: "second", preview: nil)
        #expect(first != second)
        #expect(Set([first, second]).count == 2)
        #expect(Set([first, second].map(\.id)).count == 2)
    }

    @Test("A photo keeps its identifier when the person is allowed to see it")
    func photoKeepsItsIdentifier() {
        let concealed = ProfileSummary.Photo.concealed(id: "first", preview: ImageReference(id: "blurred"))
        let visible = ProfileSummary.Photo.visible(id: "first", image: ImageReference(id: "full"))
        #expect(concealed.id == visible.id)
        #expect(concealed != visible)
    }
}
