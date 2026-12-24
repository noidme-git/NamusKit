import Foundation
import NamusKitUI
import SwiftUI

/// What a conversation's composer is doing: writing, answering an item, changing the words of one of the person's
/// own, or recording a voice message, held by a finger or locked.
enum ChatComposing: Equatable {
    case writing
    case replying(String)
    case editing(String)
    case recording(since: Date, isLocked: Bool)

    /// Whether a voice message is being recorded, held or locked.
    var isRecording: Bool {
        if case .recording = self { true } else { false }
    }
}

/// A note over a conversation's items, such as who made a group or a safety tip, with its symbol.
struct ChatNote: Equatable {
    /// What it says.
    let words: String
    /// The SF Symbol before it.
    let systemImage: String
}

/// One row of a conversation's timeline: a note, a day, the line over the first unread item, or an item in its run.
struct ChatRow: Identifiable, Equatable {
    /// What a row shows.
    enum Kind: Equatable {
        /// A note about the conversation, such as who made a group, with its symbol.
        case notice(String, systemImage: String)
        /// The day the items under it were sent on.
        case day(Date)
        /// The line over the first unread item, with how many are unread.
        case unread(Int)
        /// An item, at its place in its run of items from one author.
        case message(SampleMessage, run: RunPosition)
    }

    /// The row's identity in the timeline.
    let id: String
    /// What it shows.
    let kind: Kind
}

/// A voice message's player, as the page keeps it.
struct ChatVoice: Equatable {
    /// Where the player is.
    var state = PlaybackState.idle
    /// How far into the clip it is.
    var position = Duration.zero
    /// How fast it plays.
    var rate = 1.0
    /// Whether the person has played it.
    var isPlayed = false
}

/// What one item's row draws: the item at its place in its run, who wrote it where the conversation names them, the
/// item it answers, its voice message's player, its offer's card, and whether it's ticked. A plain value, so a change
/// to one item, or to what the person is writing, redraws that item's row alone.
struct ChatEntry: Equatable {
    /// The item.
    let message: SampleMessage
    /// Its place in its run of items from one author.
    let run: RunPosition
    /// Who wrote it, named over it: someone else, in a group; nil for the person's own and with one person.
    let author: SampleContact?
    /// The item it answers; nil for none.
    let quote: QuoteSummary?
    /// Its voice message's player.
    let voice: ChatVoice
    /// The card of the offer it makes or counters, as the conversation's offers leave it; nil for an answer, which
    /// shows as its text, and for anything else.
    let offer: OfferSummary?
    /// Whether the person may change its words.
    let canEdit: Bool
    /// Whether the person may send it again, which its Try Again does: only then does its bubble show one.
    let canRetry: Bool
    /// Whether the person is selecting items.
    let isSelecting: Bool
    /// Whether it's ticked.
    let isSelected: Bool
}

/// Everything a person does on a conversation's page, which the page hands to its ``ChatThread``.
enum ChatAction: Equatable {
    /// Send the draft, or save it over the item being edited.
    case send
    /// Send an item the person made somewhere else, such as photos or a place, as their newest. Never an offer's
    /// step: only ``makeOffer(_:)``, ``respond(_:_:)`` and ``counter(_:)`` send one, checked against the offers.
    case sendItem(SampleMessageContent)
    /// Offer an amount, in rupees, for what the conversation is about, as a new offer.
    case makeOffer(Decimal)
    /// Answer the offer the item makes or counters with a step from its card: accept, decline or withdraw it at once,
    /// or ask for the amount to counter it with.
    case respond(String, OfferSummary.Step)
    /// Counter the offer being countered with an amount, in rupees, as the sheet sends it.
    case counter(Decimal)
    /// Stop countering, as closing the sheet without sending does.
    case cancelCounter
    /// Stop replying or editing.
    case cancelComposing
    /// Answer the item.
    case reply(String)
    /// Change the words of one of the person's own items.
    case edit(String)
    /// Send a failed item again.
    case retry(String)
    /// A tap on one of an item's reactions: the person's own is taken back; someone else's stays as it is.
    case tapReaction(String, ReactionSummary.ID)
    /// Vote in a poll for an option, or take the vote back.
    case vote(String, String)
    /// Start recording a voice message, held by a finger.
    case startRecording
    /// Lock the recording, so it goes on without the finger.
    case lockRecording
    /// Send what's recorded.
    case sendRecording
    /// Throw the recording away.
    case discardRecording
    /// Start selecting items, with this one ticked.
    case select(String)
    /// Tick an item, or untick it.
    case toggleSelection(String)
    /// Ask before deleting the items ticked, for the person.
    case deleteSelected
    /// Delete the items ticked, for the person, as the question's answer does, and stop selecting.
    case confirmDeletion
    /// Keep the items ticked, as closing the question does.
    case cancelDeletion
    /// Delete one item, for the person, as its photos' full screen does.
    case delete(String)
    /// Stop selecting.
    case endSelecting
    /// Open what the item holds, at a place among its pictures: 0 for its photo, its video or its photo seen once,
    /// each of an album's photos its own. A photo or a video opens the conversation's photos and videos full screen
    /// there, and a photo seen once opens alone, once. A file, a place or a person shared opens on a page an app
    /// gives it, which the samples have none of.
    case open(String, index: Int)
    /// Start a download.
    case startTransfer(String)
    /// Stop a download.
    case cancelTransfer(String)
    /// Try a download again.
    case retryTransfer(String)
    /// Play a voice message.
    case play(String)
    /// Pause a voice message.
    case pause(String)
    /// Move a voice message's player to a place in it.
    case seek(String, Duration)
    /// Change how fast a voice message plays.
    case rate(String, Double)
    /// Load the conversation again, after a failure.
    case reload
}
