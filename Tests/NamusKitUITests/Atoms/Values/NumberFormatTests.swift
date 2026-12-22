import Foundation
import Testing
@testable import NamusKitUI

/// What a number is: which formats' numbers are whole, and which group their digits.
struct NumberFormatTests {
    /// A year was written "2,015", and a range of years with no step stored 2015.32 and showed "2015".
    @Test("Only a year's numbers are whole, and only a year's digits are never grouped", arguments: [
        (NumberFormat.number, false, true),
        (.year, true, false),
        (.currency(code: "INR"), false, true),
        (.percent, false, true),
        (.length(.centimeters), false, true),
        (.area(.squareFeet, usage: .asProvided), false, true),
        (.unit(symbol: "MP"), false, true)
    ])
    func wholeAndGrouped(format: NumberFormat, isWhole: Bool, groupsDigits: Bool) {
        #expect(format.isWhole == isWhole)
        #expect(format.groupsDigits == groupsDigits)
    }
}
