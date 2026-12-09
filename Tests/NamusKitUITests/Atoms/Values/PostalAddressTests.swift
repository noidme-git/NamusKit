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
}
