import NamusKitUITesting
import Synchronization
import SwiftUI
import Testing
@testable import NamusKitUI

/// The card as drawn: what VoiceOver reads and activates on it, what its Share says, and its covers as the app's list
/// of them changes.
extension CollectionCardTests {
    /// What the drawn card reads as: its name, how many it holds, and whether it's shared.
    static let cardWords = "Birthday ideas, 12 items, Shared"

    /// Four covers, each with words of its own for VoiceOver, as an app gives the photos of what it saved.
    static let labelledCovers = (0..<4).map {
        ImageReference(id: "saved-\($0)", accessibilityLabel: Text(verbatim: "Saved thing \($0)"))
    }

    /// A shared card of twelve things, under `log`, whose open and Share count in `runs`; disabled where not
    /// `isEnabled`.
    static func drawn(log: ComponentLog, runs: CardRuns, isEnabled: Bool = true) -> DrawnAccessibility {
        DrawnAccessibility(
            CollectionCard(String("Birthday ideas"), count: 12, covers: Self.labelledCovers, isShared: true) {
                runs.opened += 1
            } onShare: {
                runs.shared += 1
            }
            .frame(width: 180)
            .disabled(!isEnabled)
            .imageLoader(RecordingImageLoader())
            .log(log.log)
        )
    }

    /// The covers' words were read into the card's own, since it joined its parts: a cover with words would be heard
    /// in the middle of the card's name.
    @Test("VoiceOver reads the drawn card by its words alone, though its covers have words of their own")
    func drawnWords() {
        let drawn = Self.drawn(log: ComponentLog(), runs: CardRuns())
        let card = drawn.applied.filter { AccessibilityWords($0).label == Self.cardWords }
        #expect(card.count == 1, "\(drawn.applied.map(AccessibilityWords.init))")
        #expect(card.first?.element == .ignoringParts, "its covers' own words left out")
        #expect(card.first?.traits == .isButton)
        #expect(card.first.map { AccessibilityWords($0).inputLabels } == ["Birthday ideas"], "Voice Control: its name")
    }

    /// Opening was proven only through the look's seam, so a body that ran the app's action itself would have lost
    /// the log's entry with every test green.
    @Test("Activating the drawn card opens it through the app, written at info")
    func drawnOpen() throws {
        let log = ComponentLog()
        let runs = CardRuns()
        let drawn = Self.drawn(log: log, runs: runs)
        try drawn.activate(named: Self.cardWords)
        #expect(runs.opened == 1 && runs.shared == 0)
        let own = log.sink.entries.filter { $0.category == CollectionCardEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "opened")])
        // A disabled card never opens, however it's asked.
        try Self.drawn(log: log, runs: runs, isEnabled: false).activate(named: Self.cardWords)
        #expect(runs.opened == 1)
        #expect(log.sink.entries.count { $0.category == CollectionCardEvents.category } == 1)
    }

    /// In a grid of cards every Share read "Share", so VoiceOver didn't say which collection it shares, and "Tap Share"
    /// didn't say which card.
    @Test("Share reads which collection it shares; Voice Control answers to Share and to that; activation is written")
    func drawnShare() throws {
        let log = ComponentLog()
        let runs = CardRuns()
        let drawn = Self.drawn(log: log, runs: runs)
        let share = try #require(drawn.applied.first { AccessibilityWords($0).label == "Share Birthday ideas" })
        #expect(AccessibilityWords(share).inputLabels == ["Share", "Share Birthday ideas"], "the shown word first")
        try drawn.activate(named: "Share Birthday ideas")
        #expect(runs.shared == 1 && runs.opened == 0)
        let own = log.sink.entries.filter { $0.category == CollectionCardEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "shareTapped")])
        for words in ["Birthday", "saved-", "Saved thing"] {
            #expect(!log.sink.entries.contains { $0.message.contains(words) }, "\(words)")
        }
    }

    @Test("A count under none says none")
    func negativeCount() {
        #expect(String(localized: KitWords.items(-1)) == "0 items")
    }

    /// The covers were known by their places, so a thing saved first gave every cover another picture: all four went
    /// back to loading, though only one was new.
    @Test("A cover put first loads alone; the covers it moves along keep their pictures")
    func coverPutFirst() async {
        let loader = RecordingImageLoader()
        func card(_ ids: [String]) -> some View {
            CollectionCard(String("Birthday ideas"), count: 12, covers: ids.map { ImageReference(id: $0) }) {}
                .frame(width: 180)
                .imageLoader(loader)
        }
        let stage = Stage(card(["a", "b", "c", "d"]))
        await settle()
        #expect(Set(loader.identifiers) == ["a", "b", "c", "d"])
        let before = loader.identifiers.count
        stage.show(card(["e", "a", "b", "c"]))
        // The settle window: the turns the first loads took to start, and more.
        await settle()
        #expect(Array(loader.identifiers.dropFirst(before)) == ["e"], "\(loader.identifiers)")
    }
}

/// How many times a drawn card's open and Share ran.
@MainActor
final class CardRuns {
    var opened = 0
    var shared = 0
}

/// A loader that hands back a symbol for every picture, and keeps the identifiers it was asked for, first first.
final class RecordingImageLoader: ImageLoader {
    private let asked = Mutex<[String]>([])

    /// The identifiers asked for, first first.
    var identifiers: [String] {
        asked.withLock { $0 }
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        asked.withLock { $0.append(reference.id) }
        return Image(systemName: "photo")
    }
}
