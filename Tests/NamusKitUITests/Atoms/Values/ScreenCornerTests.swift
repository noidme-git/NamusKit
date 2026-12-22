import SwiftUI
import Testing
@testable import NamusKitUI

struct ScreenCornerTests {
    @Test("Each corner is in the set of its own, and in all")
    func sets() {
        for corner in ScreenCorner.allCases {
            #expect(ScreenCorner.Set(corner).corners == [corner])
            #expect(ScreenCorner.Set.all.contains(ScreenCorner.Set(corner)))
        }
        #expect(ScreenCorner.Set.all.corners == ScreenCorner.allCases)
        #expect(ScreenCorner.Set.top.corners == [.topLeading, .topTrailing])
        #expect(ScreenCorner.Set.bottom.corners == [.bottomLeading, .bottomTrailing])
        #expect(ScreenCorner.Set.leading.corners == [.topLeading, .bottomLeading])
        #expect(ScreenCorner.Set.trailing.corners == [.topTrailing, .bottomTrailing])
    }

    @Test("A corner is top or bottom and leading or trailing, at the spot SwiftUI's unit point of that name is")
    func parts() {
        for corner in ScreenCorner.allCases {
            #expect(ScreenCorner(isTop: corner.isTop, isLeading: corner.isLeading) == corner)
        }
        #expect(ScreenCorner.topLeading.spot == .topLeading)
        #expect(ScreenCorner.bottomTrailing.spot == .bottomTrailing)
    }

    @Test("The leading corners are on the left in left-to-right languages, and on the right in right-to-left ones")
    func screenSide() {
        #expect(ScreenCorner.topLeading.isOnLeft(in: .leftToRight))
        #expect(!ScreenCorner.topLeading.isOnLeft(in: .rightToLeft))
        #expect(ScreenCorner.bottomTrailing.isOnLeft(in: .rightToLeft))
    }
}
