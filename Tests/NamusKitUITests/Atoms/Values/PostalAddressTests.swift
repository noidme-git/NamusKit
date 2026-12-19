import Testing
@testable import NamusKitUI

struct PostalAddressTests {
    @Test("A country code given in lower case is kept in upper case")
    func countryCodeKeptUpperCase() {
        let address = PostalAddress(id: "home", countryCode: "in")
        #expect(address.countryCode == "IN")
    }

    @Test("A country code set in lower case is kept in upper case")
    func countryCodeSetUpperCase() {
        var address = PostalAddress(id: "home", countryCode: "IN")
        address.countryCode = "us"
        #expect(address.countryCode == "US")
    }

    @Test("Addresses that differ only in their country code's case are equal")
    func countryCodeCaseDoesNotMatter() {
        let lower = PostalAddress(id: "home", city: "Pune", countryCode: "in")
        let upper = PostalAddress(id: "home", city: "Pune", countryCode: "IN")
        #expect(lower == upper)
        #expect(Set([lower, upper]).count == 1)
    }

    @Test("An address with no country code keeps it empty")
    func noCountryCode() {
        #expect(PostalAddress(id: "home").countryCode.isEmpty)
    }

    @Test("An address has no instructions unless the app gives them")
    func noInstructions() {
        #expect(PostalAddress(id: "home", city: "Pune").instructions.isEmpty)
    }

    @Test("An address keeps its instructions as the person typed them, over more than one line")
    func instructionsKept() {
        var address = PostalAddress(id: "home", instructions: "Gate 2\nLeave it with the guard")
        #expect(address.instructions == "Gate 2\nLeave it with the guard")
        address.instructions = "Ring twice "
        #expect(address.instructions == "Ring twice ")
    }

    /// A card is drawn again only when its value changes: instructions that didn't count would leave old ones showing.
    @Test("Two addresses that differ only in their instructions are different addresses")
    func instructionsCount() {
        let gate = PostalAddress(id: "home", city: "Pune", instructions: "Use the side gate")
        let guardDesk = PostalAddress(id: "home", city: "Pune", instructions: "Leave it with the guard")
        #expect(gate != guardDesk)
        #expect(Set([gate, guardDesk]).count == 2)
        #expect(gate == PostalAddress(id: "home", city: "Pune", instructions: "Use the side gate"))
    }
}
