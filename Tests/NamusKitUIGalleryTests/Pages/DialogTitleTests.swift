import Foundation
import NamusKitUITesting
import Testing

/// The kit's confirmation dialogs, read from the code: each shows its title. On iPhone a dialog whose title is hidden
/// shows no message either, so a dialog that hid its title whenever it had a message, as the share-code template's
/// reset did, lost the very words that said what the action undoes.
struct DialogTitleTests {
    @Test("Every confirmation dialog in the kit shows its title, so the message under it, such as what a reset undoes")
    func everyDialogShowsItsTitle() throws {
        var dialogs: [String] = []
        var hidden: [String] = []
        for file in try KitSources.files(withExtension: "swift") {
            for arguments in Self.dialogArguments(in: file.text) {
                dialogs.append(file.path)
                if !arguments.contains("titleVisibility: .visible") {
                    hidden.append(file.path)
                }
            }
        }
        #expect(dialogs.contains("Templates/Sharing/ShareCodeTemplate.swift"), "the kit's dialogs are read")
        #expect(dialogs.count >= 4, "\(dialogs)")
        #expect(hidden.isEmpty, "\(hidden.joined(separator: ", "))")
    }

    @Test("A dialog's arguments are read to the parenthesis that closes them, across lines and calls inside them")
    func readsArguments() {
        let source = """
            .confirmationDialog(
                Text("Open the link?"),
                isPresented: Binding(get: { link != nil }, set: { _ in link = nil }),
                titleVisibility: .visible,
                presenting: link
            ) { _ in }
            // .confirmationDialog(title, isPresented: $isAsking) in a comment
            .confirmationDialog(title, isPresented: $isAsking, titleVisibility: message == nil ? .visible : .hidden) {}
            """
        let read = Self.dialogArguments(in: source)
        #expect(read.count == 2, "\(read)")
        #expect(read.first?.contains("presenting: link") == true)
        #expect(read.first?.contains("titleVisibility: .visible") == true)
        #expect(read.last?.contains("titleVisibility: .visible") == false)
    }

    /// The arguments of each `confirmationDialog(` call in `text`, from its opening parenthesis to the one that closes
    /// it, leaving out lines that are comments.
    static func dialogArguments(in text: String) -> [Substring] {
        let code = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        var found: [Substring] = []
        var rest = code[...]
        while let call = rest.range(of: "confirmationDialog(") {
            var depth = 1
            var end = call.upperBound
            while end < rest.endIndex, depth > 0 {
                switch rest[end] {
                case "(": depth += 1
                case ")": depth -= 1
                default: break
                }
                end = rest.index(after: end)
            }
            found.append(rest[call.upperBound..<end])
            rest = rest[end...]
        }
        return found
    }
}
