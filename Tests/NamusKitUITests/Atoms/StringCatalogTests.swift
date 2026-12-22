import Foundation
import Testing
@testable import NamusKitUI

/// The kit's own words: the String Catalog in Sources/NamusKitUI/Resources, read as source, and the strings a build
/// compiled from it.
struct StringCatalogTests { // swiftlint:disable:this type_body_length - the kit's words, a list that grows with it
    /// The words the kit's views look up: English is the key, except for the words in ``keyedWords``.
    static let kitWords: Set<String> = Set(keyedWords.keys).union([
        "Close", "More than %lld", "%lld+",
        // Text, prices and counts.
        "%@ off", "%lld percent off", "Free", "%@/%@", "%@ per %@", "Original price %@", "%@ %@", "(%@)", "Time left",
        "Less than a minute", "In stock", "Only %lld left", "Out of stock", "Not available here",
        // A stock still to come, with the day it ships.
        "Coming soon", "Pre-order", "Ships %@",
        // A count of at least so many, shown and read.
        "%@+", "%@ or more",
        // Marks and placeholders.
        "Identity verified", "Photo verified", "Phone verified", "Email verified", "Verified purchase",
        "Verified seller", "Shows what was checked", "Loading", "Couldn't load", "Hidden",
        // Timestamps that name days.
        "Today", "Yesterday", "last seen today at %@", "last seen yesterday at %@", "last seen %@ at %@",
        "last seen %@",
        // Distances.
        "%@ away", "Less than %@ away",
        // Rings and gestures.
        "In progress", "Move to top left", "Move to top right", "Move to bottom left", "Move to bottom right",
        "Choose it from the actions; a double tap does nothing", "%lld new", "All seen", "Copy", "Dismiss",
        // Ratings, pages, tags, countdowns, steps, timelines and long words.
        "Rating", "No rating", "%lld of %lld", "In common", "%lld in common", "Ending soon",
        "Step %lld of %lld, not started", "Step %lld of %lld, current", "Step %lld of %lld, done",
        "Step %lld of %lld, failed", "Shows the details", "Hides the details", "Status updated", "Read more",
        "Read less",
        // Prices, ratings, choosing and adjusting, images, failures.
        "Unavailable", "Rated %@ out of %@", "%lld ratings", "No ratings yet", "Quantity", "Decrease quantity",
        "Increase quantity", "%@, minimum", "%@, maximum", "%@ – %@", "%@ of %@", "You can choose up to %lld",
        "Remove filter %@", "Remove %@", "Sort", "Tries loading it again", "Try Again", "Still couldn't load",
        // A bar's leading actions, in their menu.
        "More actions",
        // Forms and common, batch C2.
        "Country code", "Phone number", "%@, required", "%lld/%lld", "%lld characters left",
        "%lld characters over the limit", "Show password", "Hide password", "Available in %@", "%@ is available",
        "Available now", "Learn more", "Sponsored", "Why am I seeing this ad?", "Why this ad", "Open this link?",
        "It goes to %@.", "This address is written in another alphabet, so it can look like a site you know.",
        "This address has a name before an @, which can hide the site it really goes to.",
        // A conversation's flags, reactions, voice messages, transfers, composer and calls.
        "Edited", "Starred", "Pinned", "Disappearing", "Protected", "Reactions", "%lld, including you", "+%lld",
        "%lld more", "React with %@", "More reactions", "Voice message, %@", "%@ played", "%@×", "Voice message",
        "Play", "Pause", "Change speed", "Couldn't play", "Not played", "Live voice message, %@", "Download",
        "Cancel download",
        "Cancel sending", "Waiting", "Download complete", "Download failed", "Sending complete", "Sending failed",
        "Send", "Record voice message", "Send later", "Cancel", "Recording", "Recording cancelled",
        "Scroll to newest", "Missed voice call", "Missed video call", "Declined voice call", "Declined video call",
        "Unanswered voice call", "Unanswered video call", "Cancelled voice call", "Cancelled video call",
        "Incoming voice call", "Incoming video call", "Outgoing voice call", "Outgoing video call", "%lld times",
        "Info",
        // Spoken lists, swipe actions, search, codes, copying, addresses and avatars.
        "%@, %@", "%lld left", "%@ left", "Pass", "Undo", "Highlight", "Like", "Boost", "Clear text", "Clear",
        "Recent search", "Suggestion", "Category", "Fill in %@", "Fill in", "Delete", "Code", "%lld of %@",
        "Code not accepted", "Copied", "Default", "Edit", "Online", "Edit photo", "Change photo",
        // Stacks of faces, allowances, polls, suggestions, holding to confirm, coupons and passcodes.
        "%lld more people", "%lld of %lld left", "Unlimited", "None left", "Renews in", "Renewing", "%lld votes",
        "Suggestions", "Asks you to confirm", "Coupon code", "Apply", "Applied", "Code applied",
        "Couldn't apply the code", "This code isn't valid", "This code has expired",
        "This code doesn't apply to this order", "This code has already been used", "Passcode",
        "%lld of %lld digits entered", "Delete digit", "Use Face ID", "Use Touch ID", "Use Optic ID",
        "Passcode not accepted", "Too many attempts", "Try again in", "Try again now",
        // Batch P2b: measures, sharing, the shutter, the theme picker and allowances.
        "Reached", "All done", "Contact, %@", "Take photo", "Record video", "Stop recording",
        "Recording video", "Video recording stopped", "Appearance", "Units", "%lld rows", "%@, highlighted",
        "Security code", "QR code", "Scan code", "Mark as verified", "Marked as verified",
        "This code has changed since you verified it. Compare it again.",
        // Choosing, facts, prices, ratings, swatches and filters.
        "%@ fee", "Show all", "Price details", "Total", "You save %@", "Hides the price details",
        "Shows the price details", "Write a review", "%lld stars", "Show %lld more", "Filters", "Clear all",
        "%lld applied", "Clear %@",
        // Quotes, link previews and thumbnails.
        "Replying to %@", "Quoting %@", "Original message not found", "Remove preview", "View once", "Opened",
        // Media controls.
        "Playback position", "Unmute", "Picture in Picture",
        // Lists people search, and lists of what happened.
        "Search", "No results", "Unread",
        // A conversation's row.
        "%lld unread", "Muted", "Mentions you", "typing…", "recording audio…", "sending a photo or file…", "Draft: %@",
        // A shipment's tracking.
        "Need help?",
        // The screen before a system permission.
        "Continue", "Open Settings", "It's turned off. You can turn it on in Settings.",
        "Only part of it is allowed. You can allow more in Settings.",
        "This device doesn't allow it, so it can't be turned on here.",
        // The report form.
        "Details", "Send report", "Add details to send your report.", "Thanks for letting us know.",
        "Couldn't send your report. Try again.",
        // A product's card.
        "Unsave", "Saved", "Add to cart", "In cart", "%lld colours", "In cart, %lld", "Removed from cart",
        // A cart's row.
        "Save for later", "Move to cart", "Price dropped from %@", "Price went up from %@", "Changes the options",
        // A product's variants.
        "Size chart", "Choose one", "Choose the missing options",
        // A delivery check.
        "Postal code", "Enter a valid postal code", "Couldn't check delivery. Try again.", "Delivery available",
        "Delivery not available here", "Arrives", "Delivery fee", "Pay on delivery", "Available", "Deliver to %@",
        // A product's gallery.
        "Photos",
        // A review's row.
        "Helpful", "%lld people found this helpful", "Report", "Reported",
        // A facet's section.
        "None", "%lld chosen", "%lld and up",
        // The bar above a composer.
        "Editing", "Commenting on %@", "Cancel reply", "Cancel editing", "Cancel comment",
        // A person's title.
        "Active today",
        // A person's tile in a call.
        "Speaking", "Microphone off", "Video off", "Video paused", "Pinned to the screen",
        // A request's bar: where it stands, its actions, the question before declining, and a failure.
        "Request sent", "Accepted", "Declined", "Send request", "Accept", "Decline", "Withdraw", "Remind",
        "Decline this request?", "Couldn't do that. Try again.",
        // What it announces once a request was withdrawn or a reminder sent, which change none of its words.
        "Request withdrawn", "Reminder sent",
        // A profile's tile kept hidden.
        "Hidden profile",
        // A person's safety menu.
        "More options", "Report…", "Block", "Block %@?",
        // A sheet of filters' main button.
        "Show results", "Show %lld results",
        // A profile's section: the button that asks for its hidden details.
        "Request details",
        // A call's controls; Accept, Decline and Close are the kit's shared words, and Mute is keyed as theirs.
        "End call", "Speaker", "Camera", "Flip", "Add people", "Call again",
        // A call's grid of people: VoiceOver's hints on a tile.
        "Shows this person large", "Shows everyone again",
        // A person's card: the button that opens the whole profile.
        "View profile",
        // A voice recording's bar.
        "Delete recording", "Pause recording", "Resume recording", "Recording paused", "Slide to cancel",
        // A media viewer's pages.
        "Photos and videos",
        // A form of preferences.
        "Must match", "Shows only what matches it", "%@ must match",
        // A long list's index.
        "Index",
        // A composer's attach button.
        "Attach",
        // A message's bubble.
        "Forwarded", "Forwarded many times", "Reply",
        // An album's name.
        "%lld photos", "%lld videos", "%lld photos and videos",
        // A poll's card.
        "Select one", "Select one or more", "Poll closed", "View votes",
        // A shared location's card.
        "Live until %@", "Live location ended", "Stop sharing",
        // A person's own checks.
        "Verify",
        // The bar that finds words in a conversation or a page.
        "Find", "Previous result", "Next result", "Result %lld of %lld",
        // How well something matches what a person asked for.
        "%lld of %lld match", "Hides the criteria", "Shows the criteria",
        // A list of completions floating by a field.
        "%lld suggestions",
        // A grid of a person's own photos.
        "Make Main Photo", "Move Earlier", "Move Later", "Hide from Others", "Show to Others", "Add Photo",
        "Hidden from others",
        "Add video",
        // A list of offers on an order.
        "View terms",
        "Valid till %@",
        // A choice of a delivery, pickup or appointment window.
        "Full",
        // A question about a product, with its top answer.
        "No answers yet", "See all %lld answers",
        // A choice of plans to pay in installments.
        "%lld months", "%lld payments", "%@ a month", "%@ every %@", "%@ a year", "No interest", "Interest",
        "Not available for this purchase",
        // A row of photos and videos under a heading.
        "See all",
        // A checkbox over several values while some of them are on and some off.
        "Mixed",
        // A camera's scan: how many things it found, which VoiceOver announces.
        "%lld found",
        // The count over the last picture shown of the photos and videos past it, in its short form.
        "+%@",
        // A card of a collection of saved things.
        "%lld items", "Shared", "Private", "Share", "Share %@",
        // The flash over a camera's preview.
        "Flash",
        // A price label's range of prices, read before a size or colour is chosen.
        "From %@ to %@",
        // A ring gauge's score out of a number, such as an average rating out of 5.
        "%@ out of %@"
    ])

    /// Words whose English alone is ambiguous, such as "Read", also a verb, keyed by where they're used, with their
    /// English.
    static let keyedWords: [String: String] = [
        "delivery-status.pending": "Sending", "delivery-status.sent": "Sent",
        "delivery-status.delivered": "Delivered", "delivery-status.read": "Read", "delivery-status.failed": "Not sent",
        // A step's status: "Done" and "Current" would otherwise share a button's and a location's translations.
        "step-status.upcoming": "Not started", "step-status.current": "Current", "step-status.done": "Done",
        "step-status.failed": "Failed",
        // A countdown's end, a page indicator's name, and the names of the step bar, timeline and tag list groups.
        "countdown.ended": "Ended", "page-indicator.name": "Page", "step-progress.name": "Steps",
        "status-timeline.name": "History", "tag-list.name": "Tags",
        // The stepper's trash and the cart row's button that take a line away, a verb, not a filter's "Remove %@".
        "cart-line.remove": "Remove",
        // The coupon field's button that takes an applied code away.
        "coupon-field.remove": "Remove",
        // A product card's heart, which keeps a product among the saved ones, and the button that keeps the changes to
        // a message being edited: the same English, which other languages may say apart.
        "product-card.save": "Save", "send-button.save": "Save",
        // A sheet's "Done", a request's "Requested" and its changes, and a link question's verbs.
        "footnote.done": "Done", "gated-content.requested": "Requested", "gated-content.locked": "Locked",
        "gated-content.unlocked": "Unlocked", "link-confirmation.open": "Open",
        // A badge on a voice message still arriving: "Live" is also a verb.
        "voice-clip.live": "Live",
        // A ring's "Complete", an adjective; a shared contact's verbs, and its "You", which another "You", such as a
        // sender's, may translate otherwise; and the names of looks and appearances, which are nouns here.
        "completeness-card.complete": "Complete", "shared-contact-card.message": "Message",
        "shared-contact-card.add": "Add", "shared-contact-card.you": "You",
        "theme-picker.theme": "Theme", "appearance.system": "System", "appearance.light": "Light",
        "appearance.dark": "Dark", "theme-family.glass": "Glass", "theme-family.solid": "Solid",
        "theme-family.elevated": "Elevated", "theme-family.outlined": "Outlined",
        "theme-family.immersive": "Immersive", "theme-family.high-contrast": "High contrast",
        // A table's name, as VoiceOver reaches it: "Table" is also a verb; and a cell under its column's title,
        // whose punctuation another title and value pair may want otherwise.
        "data-table.name": "Table", "data-table.cell %@ %@": "%@: %@",
        // The kinds of content a quote, a thumbnail or a list row names: nouns, such as "Contact" and "Message", which
        // a button's verbs share in English.
        "content-kind.text": "Message", "content-kind.photo": "Photo", "content-kind.video": "Video",
        "content-kind.audio": "Audio", "content-kind.document": "Document", "content-kind.location": "Location",
        "content-kind.live-location": "Live location", "content-kind.contact": "Contact",
        "content-kind.poll": "Poll", "content-kind.sticker": "Sticker",
        "content-kind.deleted": "This message was deleted",
        // What a conversation's row offers: "Pin" and "Archive" are nouns too. And who wrote its last message, whose
        // punctuation may differ from a table cell's.
        "thread-action.mark-read": "Mark as Read", "thread-action.mark-unread": "Mark as Unread",
        "thread-action.pin": "Pin", "thread-action.unpin": "Unpin", "thread-action.archive": "Archive",
        "thread-row.authored %@ %@": "%@: %@",
        // A delivery check's verbs: "Check" and "Change" are nouns too.
        "delivery-check.check": "Check", "delivery-check.change": "Change",
        // A badge on a profile not seen yet: other languages make "New" agree with what it describes, so a new
        // profile's may differ from a new message's. And "Expired", once a tile's or a request's time runs out: an
        // adjective other languages may make agree with the profile or the request.
        "profile-tile.new": "New", "profile-tile.expired": "Expired", "request-status.expired": "Expired",
        // An offer's badges once it can't be used any more: adjectives other languages may make agree with the offer.
        "promotion-list.used": "Used", "promotion-list.expired": "Expired",
        // The menu of where a call's sound goes: "Audio" is also a kind of content. And the call's own "Mute", for its
        // microphone, apart from the kit's shared "Mute", which silences a video's sound or a conversation's
        // notifications: some languages say the two otherwise.
        "call-controls.audio": "Audio", "call-controls.mute": "Mute", "kit-words.mute": "Mute",
        // Where a person's own check stands: "Verified" also marks someone else's check, as a badge's words do.
        "verification-status.verified": "Verified", "verification-status.pending": "In review",
        "verification-status.not-started": "Not verified", "verification-status.failed": "Couldn't verify",
        // How a criterion matches what a person asked for: "Matches" is also a noun, the plural of a match.
        "match-status.matches": "Matches", "match-status.differs": "Doesn't match",
        "match-status.unknown": "Not known",
        // The button on a person's answer that starts a comment on it: "Comment" is also a noun.
        "answer-card.comment": "Comment",
        // A photo's menu item that takes it off a profile, and the badge on the main photo: "Main" alone is ambiguous.
        "photo-slot.remove": "Remove", "photo-slot.main": "Main",
        // The button under a question that starts the person's answer: "Answer" is also what a call's button says.
        "question-answer-row.answer": "Answer",
        // A request bar's bookmark, which keeps a person to look at again, and a form's button that keeps changed
        // preferences: the English of a product's heart and of a message's edit, which other languages may say apart.
        "request-action-bar.save": "Save", "preference-form.save": "Save",
        // The templates' words, keyed to the template that says them: the offline bar's title and how long ago its
        // content was updated, and a flow of steps' back button, a verb, and its summary's label.
        "template-frame.offline": "You're offline", "template-frame.updated %@": "Updated %@",
        "step-flow-template.back": "Back", "step-flow-template.summary": "Summary",
        // A form's question before leaving with unsaved changes and its answers, its summary's heading, and a failed
        // save's message: "Discard" and "Keep" read otherwise elsewhere. A summary line, a field's name then its
        // problem, whose punctuation another name and message pair may want otherwise.
        "form-template.discard": "Discard Changes", "form-template.keep-editing": "Keep Editing",
        "form-template.discard-question": "Discard your changes?", "form-template.problems %lld": "%lld fields to fix",
        "form-template.save-failed": "Couldn't save. Try again.", "form-template.problem %@ %@": "%@: %@",
        // An outcome's status, as its symbol is named: "Failed" and "Pending" read otherwise on a message or a step.
        "outcome-template.success": "Success", "outcome-template.failure": "Failed",
        "outcome-template.pending": "Pending",
        // A sign-in's line under its consent checkbox after a refused submit.
        "sign-in-template.consent-needed": "Agree to continue.",
        // A disclosure row's state, an adjective: whether its content shows.
        "disclosure-row.expanded": "Expanded", "disclosure-row.collapsed": "Collapsed",
        // A place picker's button that moves its map back to where people are.
        "place-picker-template.recentre": "Show My Location",
        // A call made small, as the button that makes it full again is named, and what brings a full-screen stage's
        // hidden controls back, such as a video call's.
        "call-template.return-to-call": "Return to call", "template-stage.show-controls": "Show controls",
        // A live location's line saying when it last moved: the offline bar's "Updated" says when content was fetched.
        "location-card.updated %@": "Updated %@",
        // A camera's flash modes, read after "Flash": "On" and "Off" alone say nothing of what they're about.
        "flash-mode.off": "Off", "flash-mode.on": "On", "flash-mode.automatic": "Auto",
        "story-viewer.next": "Next", "story-viewer.previous": "Previous", // VoiceOver's, on an update full screen
        // VoiceOver's, after a comparison's attribute whose values differ among the things compared.
        "comparison-table.differs": "Values differ"
    ]

    let catalog: StringCatalog

    init() throws {
        let packageRoot = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
        let url = packageRoot.appending(path: "Sources/NamusKitUI/Resources/Localizable.xcstrings")
        catalog = try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: url))
    }

    @Test("The catalog is in English and holds exactly the kit's words")
    func holdsTheKitsWords() {
        #expect(catalog.sourceLanguage == "en")
        #expect(Set(catalog.strings.keys) == Self.kitWords)
    }

    /// "Close" was in four languages and the badge's words in English only, so VoiceOver switched language
    /// mid-screen.
    @Test("Every word ships in the same languages")
    func sameLanguages() {
        let languages = Set(catalog.strings.values.flatMap(\.localizations.keys))
        #expect(languages.contains("en"))
        for (key, entry) in catalog.strings {
            #expect(Set(entry.localizations.keys) == languages, "\(key)")
        }
    }

    @Test("Every word tells translators where it appears")
    func comments() {
        for (key, entry) in catalog.strings {
            #expect(entry.comment?.isEmpty == false, "\(key)")
        }
    }

    @Test("Each word's English is its key, or, for a word ambiguous on its own, the English its key names")
    func englishIsTheKey() throws {
        for (key, entry) in catalog.strings {
            let english = try #require(entry.localizations["en"], "\(key)")
            #expect(english.sourceForm?.value == Self.keyedWords[key] ?? key, "\(key)")
        }
        // A keyed word's English is never a key of its own, which would give it two translations to drift apart.
        #expect(Set(Self.keyedWords.values).isDisjoint(with: catalog.strings.keys))
    }

    @Test("Translations keep the number placeholders, in every form")
    func placeholders() {
        for (key, entry) in catalog.strings {
            for (language, localization) in entry.localizations {
                for (form, unit) in localization.forms {
                    #expect(unit.value.isEmpty == false, "\(key) in \(language), \(form)")
                    // A translation may number its placeholders, "%2$lld", to put them in its own order.
                    #expect(
                        Self.placeholderCount(in: unit.value) == Self.numberCount(in: key),
                        "\(key) in \(language), \(form)"
                    )
                }
            }
        }
    }

    /// How many number placeholders `value` holds, in order ("%lld") or numbered ("%2$lld").
    static func placeholderCount(in value: String) -> Int {
        value.matches(of: /%([0-9]+\$)?lld/).count
    }

    /// How many numbers `key` holds.
    static func numberCount(in key: String) -> Int {
        key.components(separatedBy: "%lld").count - 1
    }

    /// The words with two numbers whose first is a count, part of the total the second is: a language's words may
    /// agree with the count, as Telugu's verb does with "1 of 5 left", and English's with "1 of 9 matches".
    static let countsOfTotals: Set<String> = ["%lld of %lld left", "%lld of %lld digits entered", "%lld of %lld match"]

    /// "Only %lld left" was one string, so Hindi, Tamil and Telugu said "1" with the verb for many; so did Telugu's
    /// "1 of 5 left", "1 of 6 digits entered" in Hindi, Tamil and Telugu, and "1 of 9 match" in all four languages.
    ///
    /// A word with one number has a form for one and for others. A count with its total, ``countsOfTotals``, varies by
    /// the plural of its first number, through a substitution, since the String Catalog compiler must be told which
    /// number to follow. A position and a total, such as "%lld of %lld" or "Step %lld of %lld", count nothing a noun
    /// agrees with: each is one string.
    @Test("Every word that holds a count has a form for one and a form for others, in every language")
    func countsArePlural() throws {
        for (key, entry) in catalog.strings where Self.numberCount(in: key) == 1 {
            for (language, localization) in entry.localizations {
                #expect(localization.stringUnit == nil, "\(key) in \(language) has a form for every count")
                #expect(Set(localization.plural?.keys ?? [:].keys) == ["one", "other"], "\(key) in \(language)")
            }
        }
        for key in Self.countsOfTotals {
            let entry = try #require(catalog.strings[key], "\(key) is one of the kit's words")
            for (language, localization) in entry.localizations {
                let substitutions = localization.substitutions ?? [:]
                #expect(substitutions.count == 1, "\(key) in \(language) varies one number")
                let count = try #require(substitutions.values.first, "\(key) in \(language)")
                #expect(count.argNum == 1, "\(key) in \(language) follows the count, its first number")
                #expect(count.formatSpecifier == "lld", "\(key) in \(language)")
                #expect(Set(count.variations.plural?.keys ?? [:].keys) == ["one", "other"], "\(key) in \(language)")
            }
        }
    }

    @Test(
        "A built kit carries its translations",
        .enabled(
            if: BuiltStrings.areChecked,
            "Only builds that compile String Catalogs (Xcode, SwiftPM's default build system) ship translations"
        )
    )
    func builtTranslations() throws {
        let path = try #require(
            Bundle.module.path(forResource: "hi", ofType: "lproj"),
            "The release gate builds with a build system that compiles String Catalogs; this one didn't"
        )
        let hindi = try #require(Bundle(path: path))
        #expect(hindi.localizedString(forKey: "Close", value: nil, table: nil) == "बंद करें")
        // Words still awaiting a native speaker's review ship too; the release gate stops a tag until they're reviewed.
        #expect(hindi.localizedString(forKey: "In progress", value: nil, table: nil) == "जारी है")
    }
}
