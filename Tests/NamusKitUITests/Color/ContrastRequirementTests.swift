import Testing
import NamusKitUI

struct ContrastRequirementTests {
    @Test("The named requirements are WCAG 2.2's minimums", arguments: [
        (ContrastRequirement.text, 4.5), (.largeText, 3), (.nonText, 3), (.enhancedText, 7), (.enhancedLargeText, 4.5),
    ] as [(ContrastRequirement, Double)])
    func wcagValues(requirement: ContrastRequirement, ratio: Double) {
        #expect(requirement.minimumRatio == ratio)
    }

    @Test("A float literal is a requirement")
    func floatLiteral() {
        let requirement: ContrastRequirement = 5.5
        #expect(requirement == ContrastRequirement(minimumRatio: 5.5))
    }

    @Test("A ratio meets a requirement from its minimum up")
    func boundary() {
        #expect(ContrastRequirement.text.isMet(by: 4.5))
        #expect(ContrastRequirement.text.isMet(by: 21))
        #expect(ContrastRequirement.text.isMet(by: 4.4999) == false)
    }

    @Test("It reads as WCAG writes it", arguments: [
        (ContrastRequirement.text, "4.5:1"), (.nonText, "3:1"), (.enhancedText, "7:1"), (5.25, "5.25:1"),
    ] as [(ContrastRequirement, String)])
    func description(requirement: ContrastRequirement, text: String) {
        #expect(requirement.description == text)
    }

    @Test("Requirements order from the least demanding")
    func ordering() {
        #expect(ContrastRequirement.nonText < .text)
        #expect(ContrastRequirement.text < .enhancedText)
        #expect([ContrastRequirement.enhancedText, .nonText, .text].sorted() == [.nonText, .text, .enhancedText])
    }
}
