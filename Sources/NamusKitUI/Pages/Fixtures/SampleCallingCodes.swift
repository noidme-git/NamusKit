import SwiftUI

/// The calling codes the samples offer, India's first, then the United Arab Emirates' and Singapore's, each with the
/// shape of a mobile number after it.
enum SampleCallingCodes {
    /// What a mobile number takes after a calling code: how many digits, and the digits it may start with. The one
    /// owner of the samples' check of a number, and of what a form says when one doesn't fit.
    struct MobileNumber: Equatable {
        /// How many digits it takes.
        let length: Int
        /// The digits it may start with, in order.
        let leadingDigits: [Character]

        /// Whether `number` fits: digits only, as many as it takes, starting with one it may.
        func accepts(_ number: String) -> Bool {
            number.count == length
                && number.allSatisfy { $0.isASCII && $0.isNumber }
                && number.first.map(leadingDigits.contains) == true
        }

        /// What a form says of a number that doesn't fit, such as "Enter a mobile number of 8 digits, starting with
        /// 8 or 9."
        var message: String {
            let digits = leadingDigits.map(String.init)
            let starts = digits.count > 1
                ? digits.dropLast().joined(separator: ", ") + " or " + (digits.last ?? "")
                : digits.joined()
            return "Enter a mobile number of \(length) digits, starting with \(starts)."
        }
    }

    /// The codes, in the order the dialog lists them.
    static let all = [
        CallingCode(region: Locale.Region("IN"), number: 91),
        CallingCode(region: Locale.Region("AE"), number: 971),
        CallingCode(region: Locale.Region("SG"), number: 65)
    ]

    /// What a mobile number takes after `code`: ten digits from 6 to 9 first in India, nine from a 5 in the United
    /// Arab Emirates, and eight from an 8 or a 9 in Singapore.
    static func mobileNumber(after code: CallingCode) -> MobileNumber {
        switch code.number {
        case 971: MobileNumber(length: 9, leadingDigits: ["5"])
        case 65: MobileNumber(length: 8, leadingDigits: ["8", "9"])
        default: MobileNumber(length: 10, leadingDigits: ["6", "7", "8", "9"])
        }
    }

    /// `code` as the dialog lists it, in `locale`: the region's name, then its digits after a "+" in the locale's
    /// numbering, inside a left-to-right isolate (U+2066 to U+2069), so the "+" leads them in a right-to-left
    /// language too.
    static func title(of code: CallingCode, in locale: Locale) -> String {
        let name = locale.localizedString(forRegionCode: code.region.identifier) ?? code.region.identifier
        let digits = code.number.formatted(.number.grouping(.never).locale(locale))
        return "\(name) \u{2066}+\(digits)\u{2069}"
    }

    /// `number` after `code`, as a line about where a code went says it: "+91 9000000100", inside a left-to-right
    /// isolate, so it reads the same way in a right-to-left language.
    static func fullNumber(_ number: String, after code: CallingCode) -> String {
        "\u{2066}+\(code.number) \(number)\u{2069}"
    }
}

extension View {
    /// The dialog that offers the samples' calling codes while `isPresented`, setting `selection` to the one chosen.
    func sampleCallingCodeDialog(isPresented: Binding<Bool>, selection: Binding<CallingCode>) -> some View {
        modifier(SampleCallingCodeDialog(isPresented: isPresented, selection: selection))
    }
}

/// The samples' dialog of calling codes, each by its region's name and code in the reader's language.
private struct SampleCallingCodeDialog: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var selection: CallingCode

    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        content.confirmationDialog(String("Country code"), isPresented: $isPresented, titleVisibility: .visible) {
            ForEach(SampleCallingCodes.all, id: \.self) { code in
                Button(SampleCallingCodes.title(of: code, in: locale)) {
                    selection = code
                }
            }
        }
    }
}
