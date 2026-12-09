import Foundation
import Testing
import NamusKitSync

struct DuplicateFilterTests {
    @Test func theFirstCopyIsNewAndTheNextIsADuplicate() {
        var filter = DuplicateFilter<String>(capacity: 10)

        #expect(filter.insert("1") == true)
        #expect(filter.insert("1") == false)
        #expect(filter.contains("1"))
        #expect(filter.contains("2") == false)
        #expect(filter.count == 1)
    }

    @Test func aFullFilterForgetsTheOldestIdentifier() {
        var filter = DuplicateFilter<String>(capacity: 3)
        for id in ["1", "2", "3", "4"] {
            filter.insert(id)
        }

        #expect(filter.contains("1") == false)
        #expect(filter.contains("2"))
        #expect(filter.contains("4"))
        #expect(filter.count == 3)
        #expect(filter.insert("1") == true)
    }

    @Test func aCopyDoesntMakeTheFilterRememberAnIdentifierForLonger() {
        var filter = DuplicateFilter<String>(capacity: 2)
        filter.insert("1")
        filter.insert("2")
        filter.insert("1")
        filter.insert("3")

        #expect(filter.contains("1") == false)
        #expect(filter.contains("2"))
        #expect(filter.contains("3"))
    }

    @Test func aFilterOfOneRemembersTheLastIdentifier() {
        var filter = DuplicateFilter<Int>(capacity: 1)

        #expect(filter.insert(1) == true)
        #expect(filter.insert(2) == true)
        #expect(filter.insert(1) == true)
        #expect(filter.insert(1) == false)
    }

    @Test func removeAllForgetsEverything() {
        var filter = DuplicateFilter<String>(capacity: 4)
        filter.insert("1")
        filter.insert("2")

        filter.removeAll()

        #expect(filter.count == 0)
        #expect(filter.insert("1") == true)
        #expect(filter.capacity == 4)
    }

    @Test func identifiersCanBeAnyHashableValue() {
        struct Sighting: Hashable, Sendable, Codable {
            let sender: String
            let id: String
        }
        var filter = DuplicateFilter<Sighting>(capacity: 10)

        #expect(filter.insert(Sighting(sender: "ana", id: "1")) == true)
        #expect(filter.insert(Sighting(sender: "bo", id: "1")) == true)
        #expect(filter.insert(Sighting(sender: "ana", id: "1")) == false)
    }

    @Test func aSavedFilterComesBackTheSame() throws {
        var filter = DuplicateFilter<String>(capacity: 3)
        for id in ["1", "2", "3", "4"] {
            filter.insert(id)
        }

        let data = try JSONEncoder().encode(filter)
        var decoded = try JSONDecoder().decode(DuplicateFilter<String>.self, from: data)

        #expect(decoded == filter)
        #expect(decoded.insert("2") == false)
        // The oldest is still the first to go.
        decoded.insert("5")
        #expect(decoded.contains("2") == false)
        #expect(decoded.contains("3"))
    }

    @Test func aSavedFilterWithMoreIdentifiersThanItsCapacityKeepsTheNewest() throws {
        let data = Data(#"{"capacity":2,"ids":["1","2","3"]}"#.utf8)

        let filter = try JSONDecoder().decode(DuplicateFilter<String>.self, from: data)

        #expect(filter.contains("1") == false)
        #expect(filter.contains("2"))
        #expect(filter.contains("3"))
    }

    @Test func aSavedFilterWithoutRoomIsRefused() {
        let data = Data(#"{"capacity":0,"ids":[]}"#.utf8)

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DuplicateFilter<String>.self, from: data)
        }
    }

    @Test func filtersAreEqualWhenTheyRememberTheSameInTheSameOrder() {
        var first = DuplicateFilter<String>(capacity: 2)
        var second = DuplicateFilter<String>(capacity: 2)
        for id in ["1", "2", "3"] {
            first.insert(id)
        }
        for id in ["2", "3"] {
            second.insert(id)
        }
        var reordered = DuplicateFilter<String>(capacity: 2)
        reordered.insert("3")
        reordered.insert("2")

        #expect(first == second)
        #expect(first != reordered)
        #expect(first != DuplicateFilter<String>(capacity: 3))
    }
}
