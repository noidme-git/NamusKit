import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// How an app's people map to Nostr keys: the neutral mapping, where a person's ID is their key's `npub` (NIP-19), and
/// an app's own.
struct PersonKeysTests {
    /// NIP-19's sample public key in its `npub` form.
    static let npub = "npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg"

    @Test func underNpubAPersonIsTheirKeysNpub() throws {
        let key = try PublicKey(hexEncoded: "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e")
        let person = try #require(PersonKeys.npub.person(for: key))

        #expect(person.rawValue == Self.npub)
        #expect(PersonKeys.npub.key(for: person) == key)
    }

    @Test(arguments: ["alice", "bob", "carol"])
    func underNpubEveryKeyComesBackFromItsPerson(seed: String) throws {
        let key = PrivateKey(testSeed: seed).publicKey
        let person = try #require(PersonKeys.npub.person(for: key))
        #expect(PersonKeys.npub.key(for: person) == key)
    }

    @Test(arguments: [
        // Another scheme's identifiers: a key in hex, as a fingerprint is written, and an account's name.
        "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e",
        "alice@example.com",
        // A private key, a note and a profile link are no person's ID either.
        "nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5",
        "note1a6hkqxwn2wv43q3wvgl6srl223vsqwndn0al0yq5kq0anwc3634sd2mrmx",
        "nprofile1qqs8ul5ug253hlh3n75jne0a5xmjur4urfxpzst88cnegg6ds6ka7nsz6vqwn",
        // An npub with a changed character, and one in capitals, which isn't the ID its key gives.
        "npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjpta",
        "NPUB10ELFCS4FR0L0R8AF98JLMGDH9C8TCXJVZ9QKW038JS35MP4DMA8QZVJPTG"
    ])
    func underNpubAPersonIDThatIsntAnNpubHasNoKey(text: String) throws {
        let person = try #require(PersonID(rawValue: text))
        #expect(PersonKeys.npub.key(for: person) == nil)
    }

    @Test func anAppPassesItsOwnMapping() throws {
        let alice = PrivateKey(testSeed: "alice").publicKey
        let contact = try #require(PersonID(rawValue: "contact-1"))
        let keys = PersonKeys(
            key: { $0 == contact ? alice : nil },
            person: { $0 == alice ? contact : nil }
        )

        #expect(keys.key(for: contact) == alice)
        #expect(keys.person(for: alice) == contact)
        #expect(keys.person(for: PrivateKey(testSeed: "bob").publicKey) == nil)
        let alicesNpub = try #require(PersonID(rawValue: alice.npub))
        #expect(keys.key(for: alicesNpub) == nil)
    }
}
