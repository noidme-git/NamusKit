import Foundation
import NamusKitChatUI
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitChatsUI

/// Which rows each filter shows, and what an app's badge counts.
struct InboxFilterTests {
    /// A row with only what the filters read.
    func row(
        _ id: ConversationRecord.ID,
        isGroup: Bool = false,
        unread: Int = 0,
        isMarkedUnread: Bool = false,
        mentionsYou: Bool = false,
        isMuted: Bool = false,
        isPinned: Bool = false,
        isArchived: Bool = false,
        isRequest: Bool = false,
        isContact: Bool = false
    ) -> InboxRow {
        InboxRow(
            id: id,
            summary: ThreadSummary(
                id: id.rawValue,
                title: "Row",
                isGroup: isGroup,
                unreadCount: unread,
                isMarkedUnread: isMarkedUnread,
                mentionsYou: mentionsYou,
                isMuted: isMuted,
                isPinned: isPinned
            ),
            isArchived: isArchived,
            isRequest: isRequest,
            isContact: isContact
        )
    }

    let ana = ConversationRecord.ID.direct(Cast.ana)
    let ben = ConversationRecord.ID.direct(Cast.ben)
    let team = ConversationRecord.ID.group("team")

    @Test func allShowsEverythingButArchivedRowsAndRequests() {
        #expect(InboxFilter.all.includes(row(ana)))
        #expect(InboxFilter.all.includes(row(team, isGroup: true)))
        #expect(!InboxFilter.all.includes(row(ana, isArchived: true)))
        #expect(!InboxFilter.all.includes(row(ana, isRequest: true)))
    }

    @Test func unreadShowsUnreadAndMarkedRowsOfTheMainList() {
        #expect(InboxFilter.unread.includes(row(ana, unread: 1)))
        #expect(InboxFilter.unread.includes(row(ana, isMarkedUnread: true)))
        #expect(!InboxFilter.unread.includes(row(ana)))
        #expect(!InboxFilter.unread.includes(row(ana, unread: 1, isArchived: true)))
        #expect(!InboxFilter.unread.includes(row(ana, unread: 1, isRequest: true)))
    }

    @Test func groupsAndContactsShowTheirKind() {
        #expect(InboxFilter.groups.includes(row(team, isGroup: true)))
        #expect(!InboxFilter.groups.includes(row(ana, isContact: true)))
        #expect(InboxFilter.contacts.includes(row(ana, isContact: true)))
        #expect(!InboxFilter.contacts.includes(row(ben)))
        #expect(!InboxFilter.contacts.includes(row(ana, isArchived: true, isContact: true)))
    }

    @Test func theArchiveAndTheRequestsShowOnlyTheirOwn() {
        #expect(InboxFilter.archived.includes(row(ana, isArchived: true)))
        #expect(!InboxFilter.archived.includes(row(ana)))
        #expect(!InboxFilter.archived.includes(row(ana, isArchived: true, isRequest: true)))
        #expect(InboxFilter.requests.includes(row(ana, isRequest: true)))
        #expect(InboxFilter.requests.includes(row(ana, isArchived: true, isRequest: true)))
        #expect(!InboxFilter.requests.includes(row(ana)))
    }

    @Test func aFolderShowsItsConversationsOfTheMainList() {
        let folder = InboxFilter.folder(UUID())
        #expect(folder.includes(row(ana), folder: [ana]))
        #expect(!folder.includes(row(ben), folder: [ana]))
        #expect(!folder.includes(row(ana, isArchived: true), folder: [ana]))
        #expect(!folder.includes(row(ana)))
    }

    @Test func filtersHaveNamesForLogsThatNeverHoldAFoldersName() {
        let names = [InboxFilter.all, .unread, .groups, .contacts, .archived, .requests, .folder(UUID())].map(\.logName)
        #expect(names == ["all", "unread", "groups", "contacts", "archived", "requests", "folder"])
    }

    // MARK: The app's own filters

    /// A filter of the app's that shows conversations about something, as one of the things the person sells.
    func selling(_ title: String = "Selling", matching matches: @escaping @Sendable (InboxRow) -> Bool) -> InboxFilter {
        .custom(id: "selling", title: Text(verbatim: title), matches: matches)
    }

    @Test func customFilterShowsOnlyMatchingMainListRows() {
        let bike = Sample.subject("bike")
        let filter = selling { $0.subject == bike }
        var about = row(ana)
        about.subject = bike
        #expect(filter.includes(about))
        #expect(!filter.includes(row(ben)))
        var archived = row(ana, isArchived: true)
        archived.subject = bike
        #expect(!filter.includes(archived))
        var request = row(ana, isRequest: true)
        request.subject = bike
        #expect(!filter.includes(request))
        #expect(!filter.isStandard)
    }

    @Test func customFiltersEqualByIDAlone() {
        let first = selling { _ in true }
        let renamed = selling("On sale") { _ in false }
        let other = InboxFilter.custom(id: "buying", title: Text(verbatim: "Selling"), matches: { _ in true })
        #expect(first == renamed)
        #expect(first.hashValue == renamed.hashValue)
        #expect(Set([first, renamed, other]).count == 2)
        #expect(first != other)
        #expect(first != .all)
        #expect(InboxFilter.folder(UUID()) != .custom(id: "folder", title: Text(verbatim: ""), matches: { _ in true }))
    }

    @Test func customFilterLogsNoIDOrTitle() {
        #expect(selling { _ in true }.logName == "custom")
    }

    // MARK: Counts

    @Test func theBadgeCountsUnreadUnmutedRowsOfTheMainList() {
        let rows = [
            row(ana, unread: 3),
            row(ben, isMarkedUnread: true),
            row(team, unread: 1, isMuted: true),
            row(.group("archived"), unread: 1, isArchived: true),
            row(.group("request"), unread: 1, isRequest: true),
            row(.group("read"))
        ]
        #expect(InboxCounts.badgeCount(of: rows) == 2)
    }

    @Test func aReplyToThePersonCountsEvenMutedOrArchivedButNotInARequest() {
        let rows = [
            row(team, unread: 1, mentionsYou: true, isMuted: true),
            row(.group("archived"), unread: 1, mentionsYou: true, isArchived: true),
            row(.group("request"), unread: 1, mentionsYou: true, isRequest: true)
        ]
        #expect(InboxCounts.badgeCount(of: rows) == 2)
    }

    @Test func thePinLimitCountsOnlyPinsTheMainListShows() {
        let rows = [
            row(ana, isPinned: true),
            row(ben, isPinned: true, isRequest: true),
            row(team)
        ]
        #expect(InboxCounts.shownPinCount(of: rows) == 1)
    }
}
