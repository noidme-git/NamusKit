import Foundation
import NamusKitCore
import NamusKitModeration
import Testing
@testable import NamusKitContactsUI

extension LogCoverageTests {
    // MARK: Blocks

    @Test("The list logs a block a full block list refuses at warning, by the error's type and case")
    func listBlockListFull() async throws {
        let world = World(blockLimits: BlockList.Limits(maximumItems: 1))
        try await world.blocks.block(.word("zebra"))
        let list = world.list()
        _ = try? await list.block(Cast.ada.id)

        let refusal = world.sink.entries.first { $0.message.hasPrefix("Couldn't block") }
        #expect(refusal?.level == .warning)
        #expect(refusal?.category == "contacts-ui.list")
        #expect(refusal?.message == "Couldn't block \(world.redactor.redact(Cast.ada.id)): ModerationError.listFull")
    }
}
