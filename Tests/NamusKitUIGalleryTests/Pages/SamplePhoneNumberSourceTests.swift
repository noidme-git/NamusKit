import Foundation
import NamusKitUITesting
import Testing

/// The kit's previews, the gallery's samples and both kits' tests show phone numbers only from `SamplePhoneNumber`,
/// in the range Ofcom keeps for drama, so none of them writes digits that could reach someone's phone. Before it, the
/// samples wrote Indian numbers of their own, which nothing kept from belonging to someone.
@Suite("Sample phone numbers in the sources")
struct SamplePhoneNumberSourceTests {
    /// The folders read: the kit, the gallery, and their tests, each found from the kit's sources.
    private static let folders: [URL] = {
        let package = KitSources.root.deletingLastPathComponent().deletingLastPathComponent()
        return [
            KitSources.root,
            KitSources.gallery,
            package.appending(path: "Tests/NamusKitUITests"),
            package.appending(path: "Tests/NamusKitUIGalleryTests")
        ]
    }()

    /// The files that write the range's digits on purpose: its owner's tests, and this check's own.
    private static let exempt: Set = [
        "Atoms/Previews/SamplePhoneNumberTests.swift",
        "Pages/SamplePhoneNumberSourceTests.swift"
    ]

    /// The string literals in `text`'s code, outside its comments, that read as a phone number: a "+" before six digits
    /// or more, as an international number or a phone link writes it, or ten digits, the first from 6 to 9, as a
    /// mobile number is typed after its code; spaces and dashes between the digits aside.
    static func phoneNumbers(in text: String) -> [String] {
        text.split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .flatMap { line in line.matches(of: /"([^"\n]*)"/).map { String($0.output.1) } }
            .filter { literal in
                let bare = literal.filter { $0 != " " && $0 != "-" }
                let digits = bare.filter { $0.isASCII && $0.isNumber }
                let international = bare.wholeMatch(of: /(?:tel:)?\+\d{6,}/) != nil
                let mobile = digits.count == 10 && bare == digits && "6789".contains(digits.first ?? "0")
                return international || mobile
            }
    }

    @Test("The check finds a number written in full, typed after its code, or as a link, and nothing else")
    func finds() {
        let text = """
            Text(verbatim: "+44 20 7946 0123")
            var phone = "7700900123"
            tap("tel:+442079460123")
            let digits = "0123456789"
            let code = "135791"
            let price = "+₹1,299"
            /// Shows "+44 20 7946 0000" in a comment.
            """
        #expect(Self.phoneNumbers(in: text) == ["+44 20 7946 0123", "7700900123", "tel:+442079460123"])
    }

    @Test("No source of the kit, the gallery or their tests writes a phone number of its own")
    func none() throws {
        var found: [String] = []
        for folder in Self.folders {
            let files = try KitSources.files(withExtension: "swift", in: folder)
            for file in files where !Self.exempt.contains(file.path) {
                found += Self.phoneNumbers(in: file.text).map { "\(file.path): \($0)" }
            }
        }
        #expect(found.isEmpty, "\(found)")
    }
}
