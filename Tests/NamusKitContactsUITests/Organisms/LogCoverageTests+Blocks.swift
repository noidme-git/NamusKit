import Foundation
import NamusKitCore
import NamusKitModeration
import Testing
@testable import NamusKitContactsUI

extension LogCoverageTests {
    // MARK: Blocks

    /// A screen that blocks people in the app's block list, by the category it writes under.
    enum BlockingScreen: String, CaseIterable, Sendable {
        case list = "contacts-ui.list"
        case profile = "contacts-ui.profile"
    }

    @Test(
        "A block a full block list refuses is a warning under the screen's category, by the error's type and case",
        arguments: BlockingScreen.allCases
    )
    func blockListFull(on screen: BlockingScreen) async throws {
        let world = World(blockLimits: BlockList.Limits(maximumItems: 1))
        try await world.blocks.block(.word("zebra"))
        switch screen {
        case .list:
            _ = try? await world.list().block(Cast.ada.id)
        case .profile:
            _ = try? await world.profile(of: Cast.ada).block()
        }

        let refusal = world.sink.entries.first { $0.message.hasPrefix("Couldn't block") }
        #expect(refusal?.level == .warning)
        #expect(refusal?.category == screen.rawValue)
        #expect(refusal?.message == "Couldn't block \(world.redactor.redact(Cast.ada.id)): ModerationError.listFull")
    }
}
