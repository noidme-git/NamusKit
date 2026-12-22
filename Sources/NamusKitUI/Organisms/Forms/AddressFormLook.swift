import SwiftUI

/// How an address form reads and writes the parts of an address, what it offers to choose from, and what it writes:
/// pure value code, which its events write.
enum AddressFormLook {
    /// The symbol at the end of the region's field, saying it opens a list.
    static let regionSymbol = "chevron.down"

    /// What's typed in `part` of `address`: a line past the last reads as empty; nil for a part that's chosen, not
    /// typed.
    static func text(of part: PostalAddress.Part, in address: PostalAddress) -> String? {
        switch part {
        case .recipientName: address.recipientName
        case .phoneNumber: address.phoneNumber
        case .line(let index): address.lines.indices.contains(index) ? address.lines[index] : ""
        case .locality: address.locality
        case .landmark: address.landmark
        case .city: address.city
        case .postalCode: address.postalCode
        case .instructions: address.instructions
        case .region, .label, .isDefault: nil
        }
    }

    /// `address` with `text` typed in `part`; unchanged for a part that's chosen, not typed. A line past the last
    /// fills the lines before it with nothing, and the lines left empty at the end are dropped.
    static func setting(_ part: PostalAddress.Part, to text: String, in address: PostalAddress) -> PostalAddress {
        var address = address
        switch part {
        case .recipientName: address.recipientName = text
        case .phoneNumber: address.phoneNumber = text
        case .line(let index): address.lines = lines(address.lines, setting: index, to: text)
        case .locality: address.locality = text
        case .landmark: address.landmark = text
        case .city: address.city = text
        case .postalCode: address.postalCode = text
        case .instructions: address.instructions = text
        case .region, .label, .isDefault: break
        }
        return address
    }

    /// `lines` with line `index` set to `text`, padded with empty lines up to it, and without empty lines at the end.
    private static func lines(_ lines: [String], setting index: Int, to text: String) -> [String] {
        guard index >= 0 else { return lines }
        var lines = lines
        while lines.count <= index {
            lines.append("")
        }
        lines[index] = text
        while lines.last?.isEmpty == true {
            lines.removeLast()
        }
        return lines
    }

    /// What's typed in `part` of the address `address` holds, as a binding that writes it back.
    @MainActor
    static func binding(for part: PostalAddress.Part, in address: Binding<PostalAddress>) -> Binding<String> {
        Binding {
            text(of: part, in: address.wrappedValue) ?? ""
        } set: { text in
            address.wrappedValue = setting(part, to: text, in: address.wrappedValue)
        }
    }

    /// What a part chosen from the app's list offers: the app's `options`, each once, after what the address holds,
    /// `current`, where the list lacks it, so nothing saved is lost, and it still shows chosen: a region the list
    /// doesn't name, or a label saved in other words, such as before the app's language changed.
    static func choices(_ options: [String], keeping current: String) -> [String] {
        let choices = options.uniqued()
        guard !current.isEmpty, !choices.contains(current) else { return choices }
        return [current] + choices
    }

    /// The label's chips: the app's words, each once, after the label the address holds where they lack it, each
    /// identified and titled by the word as given.
    static func labelOptions(_ words: [String], current: String) -> [FilterFacet.Option] {
        choices(words, keeping: current).map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
    }

    /// What the region's field shows: the region chosen, or the app's `prompt` while none is.
    static func regionShown(_ region: String, prompt: Text) -> Text {
        region.isEmpty ? prompt : Text(verbatim: region)
    }

    /// How the region's field shows it: as typed text is, in the body's look, and the prompt in the quieter text
    /// colour, as a field's prompt is, until a region is chosen.
    static func regionLook(isChosen: Bool) -> TextLook {
        TextLook(.body, coloring: isChosen ? .primary : .secondary)
    }

    /// What VoiceOver hears of the region's menu, besides the name its form field's label gives it: the region chosen,
    /// or the app's prompt while none is, as its value.
    static func regionAccessibility(_ region: String, prompt: Text) -> ViewAccessibility {
        ViewAccessibility(value: .given(regionShown(region, prompt: prompt)))
    }

    /// The chip chosen for the label `address` holds, nil for none; choosing one keeps its word as the label, and
    /// clearing it leaves the label empty.
    @MainActor
    static func labelSelection(of address: Binding<PostalAddress>) -> Binding<String?> {
        Binding {
            address.wrappedValue.label.isEmpty ? nil : address.wrappedValue.label
        } set: { word in
            address.wrappedValue.label = word ?? ""
        }
    }

    /// The kit's name for `part` in the log, such as "city", or "line2" for the second line: never the app's words.
    /// Each is spelled out, one a case, so renaming a case never changes what the log says.
    static func logName(of part: PostalAddress.Part) -> String { // swiftlint:disable:this cyclomatic_complexity
        switch part {
        case .recipientName: "recipientName"
        case .phoneNumber: "phoneNumber"
        case .line(let index): "line\(index + 1)"
        case .locality: "locality"
        case .landmark: "landmark"
        case .city: "city"
        case .region: "region"
        case .postalCode: "postalCode"
        case .instructions: "instructions"
        case .label: "label"
        case .isDefault: "isDefault"
        }
    }

    #if os(iOS)
    /// What the system fills `part` in with, from the person's own card and the addresses it knows; nil for a part it
    /// has nothing for, such as a third line, which would repeat the second.
    static func contentType(of part: PostalAddress.Part) -> UITextContentType? {
        switch part {
        case .recipientName: .name
        case .phoneNumber: .telephoneNumber
        case .line(0): .streetAddressLine1
        case .line(1): .streetAddressLine2
        case .line: nil
        case .locality: .sublocality
        case .city: .addressCity
        case .region: .addressState
        case .postalCode: .postalCode
        case .landmark, .instructions, .label, .isDefault: nil
        }
    }
    #endif
}

/// What an address form writes to the log, through ``FormPartEvents``, under "ui.address-form": that it shows, each
/// part in error and each part edited. Never the address, the phone number, the calling code, a label or what was
/// typed.
enum AddressFormEvents {
    /// The category its entries carry.
    static let category = "ui.address-form"
}
