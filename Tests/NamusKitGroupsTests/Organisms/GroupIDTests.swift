import Foundation
@testable import NamusKitGroups
import NamusKitIdentity
import Testing

struct GroupIDTests {
    @Test("A group ID reads back from its hex text, in either case, and from its Codable form")
    func roundTrips() throws {
        let id = try GroupID(rawRepresentation: Data((0 ..< 32).map { UInt8($0 * 7 % 256) }))

        #expect(try GroupID(hexEncoded: id.hexEncodedString()) == id)
        #expect(try GroupID(hexEncoded: id.hexEncodedString().uppercased()) == id)
        #expect(id.description == id.hexEncodedString())
        #expect(id.hexEncodedString().count == 64)
        let encoded = try JSONEncoder().encode([id])
        #expect(try JSONDecoder().decode([GroupID].self, from: encoded) == [id])
    }

    @Test("Bytes or text that aren't 32 bytes aren't a group ID")
    func refusesWrongLengths() {
        #expect(throws: GroupsError.malformedData) { try GroupID(rawRepresentation: Data(count: 31)) }
        #expect(throws: GroupsError.malformedData) { try GroupID(rawRepresentation: Data(count: 33)) }
        #expect(throws: GroupsError.malformedData) { try GroupID(hexEncoded: String(repeating: "a", count: 63)) }
        #expect(throws: GroupsError.malformedData) { try GroupID(hexEncoded: String(repeating: "g", count: 64)) }
        #expect(throws: (any Error).self) { try JSONDecoder().decode([GroupID].self, from: Data(#"["abc"]"#.utf8)) }
    }

    @Test("A group's ID is the identifier of the record that created it")
    func isTheCreationsIdentifier() throws {
        let creation = try Records.creation(by: Identity())

        #expect(creation.groupID.rawRepresentation == creation.id.rawRepresentation)
        #expect(RecordID(creation.groupID) == creation.id)
    }

    @Test("Two groups made alike by one creator at one moment get different IDs")
    func nonceKeepsGroupsApart() async throws {
        let clock = TestClock()
        let ada = Device(clock: clock)

        let first = try await ada.store.create(named: "Climbing", members: [])
        let second = try await ada.store.create(named: "Climbing", members: [])
        let firstCreation = try #require(try await ada.store.held(first.state.id)?.history.orderedRecords.first)
        let secondCreation = try #require(try await ada.store.held(second.state.id)?.history.orderedRecords.first)

        // Everything but the nonce is alike, so the signed bytes differ only because the nonces do.
        guard case .create(let firstNonce, let firstName, let firstMembers) = firstCreation.body,
              case .create(let secondNonce, let secondName, let secondMembers) = secondCreation.body else {
            Issue.record("Expected two creations")
            return
        }
        #expect(firstName == secondName)
        #expect(firstMembers == secondMembers)
        #expect(firstCreation.milliseconds == secondCreation.milliseconds)
        #expect(firstNonce != secondNonce)
        #expect(firstCreation.signedBytes != secondCreation.signedBytes)
        #expect(first.state.id != second.state.id)
        #expect(try await ada.store.groups().count == 2)
    }
}

struct GroupNameTests {
    @Test("Runs of whitespace become one space, and none is left at either end")
    func collapsesWhitespace() {
        #expect(GroupName.clean("  Saturday \n\t climbing  ") == "Saturday climbing")
        #expect(GroupName.clean(" \n ") == "")
        #expect(GroupName.clean("") == "")
    }

    @Test("A subdivision flag keeps its tags; tags anywhere else go")
    func keepsEmojiTagSequences() {
        let england = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}"

        #expect(GroupName.clean("\(england) fans") == "\(england) fans")
        #expect(GroupName.clean("Climb\u{E0067}ing") == "Climbing")
        #expect(GroupName.clean("\u{1F3F4} \u{E0067}\u{E007F}") == "\u{1F3F4}")
    }

    @Test("Characters that hide or reorder text go; the joiners scripts and emoji need stay")
    func dropsHiddenCharacters() {
        #expect(GroupName.clean("Climb\u{202E}ing\u{200B}") == "Climbing")
        #expect(GroupName.clean("\u{2066}Trip\u{2069}") == "Trip")
        #expect(GroupName.clean("a\u{0007}b") == "ab")
        let joinedEmoji = "\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(GroupName.clean(joinedEmoji) == joinedEmoji)
        #expect(GroupName.clean("क्\u{200D}ष") == "क्\u{200D}ष")
    }

    @Test("A letter keeps at most four combining marks")
    func limitsCombiningMarks() {
        let stacked = "a" + String(repeating: "\u{0301}", count: 9)
        #expect(GroupName.clean(stacked).unicodeScalars.count == 5)
    }

    @Test("A name is cut to its most characters, never inside one")
    func cutsLongNames() {
        let long = String(repeating: "é", count: 150)
        let cleaned = GroupName.clean(long)

        #expect(cleaned.count == GroupState.maximumNameLength)
        #expect(cleaned.utf8.count <= GroupName.maximumByteCount)
        let emoji = String(repeating: "\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}", count: 60)
        #expect(GroupName.clean(emoji).utf8.count <= GroupName.maximumByteCount)
    }

    @Test("Names are put in composed form, so equal names look equal")
    func composes() {
        #expect(GroupName.clean("Cafe\u{0301}") == "Café")
    }
}
