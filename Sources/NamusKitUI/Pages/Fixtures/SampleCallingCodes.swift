import SwiftUI

/// The calling codes the samples offer, India's first, then the United Arab Emirates' and Singapore's, with how many
/// digits a mobile number takes after each.
enum SampleCallingCodes {
    /// The codes, in the order the dialog lists them.
    static let all = [
        CallingCode(region: Locale.Region("IN"), number: 91),
        CallingCode(region: Locale.Region("AE"), number: 971),
        CallingCode(region: Locale.Region("SG"), number: 65)
    ]

    /// The code as the dialog lists it.
    static func title(of code: CallingCode) -> String {
        "+\(code.number)"
    }

    /// How many digits a mobile number takes after `code`.
    static func numberLength(of code: CallingCode) -> Int {
        switch code.number {
        case 971: 9
        case 65: 8
        default: 10
        }
    }
}

extension View {
    /// The dialog that offers the samples' calling codes while `isPresented`, setting `selection` to the one chosen.
    func sampleCallingCodeDialog(isPresented: Binding<Bool>, selection: Binding<CallingCode>) -> some View {
        confirmationDialog(String("Country code"), isPresented: isPresented, titleVisibility: .visible) {
            ForEach(SampleCallingCodes.all, id: \.self) { code in
                Button(SampleCallingCodes.title(of: code)) {
                    selection.wrappedValue = code
                }
            }
        }
    }
}
