import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitChatsUI

/// The small values a row is made of: its title, its last item, and the inbox's own values.
struct AdapterTests {
    let chat = Sample.direct(with: Cast.ana)

    var directory: TestDirectory {
        var directory = TestDirectory()
        directory.addContact(Cast.ana, named: "Ana")
        directory.addContact(Cast.ben, named: "Ben")
        return directory
    }

    // MARK: Titles

    @Test func aConversationWithOnePersonIsCalledByItsTitleElseTheNameTheAppVouchesFor() {
        #expect(ConversationTitle.title(of: chat, directory: directory) == "Ana")
        let titled = Sample.direct(with: Cast.ana, title: "Mum's phone")
        #expect(ConversationTitle.title(of: titled, directory: directory) == "Mum's phone")
        let blankTitle = Sample.direct(with: Cast.ana, title: "  ")
        #expect(ConversationTitle.title(of: blankTitle, directory: directory) == "Ana")
    }

    @Test func someoneUnknownIsCalledWhatTheAppCallsThemAndNeverWhatTheyClaim() {
        var directory = directory
        directory.people[Cast.cleo] = InboxPerson(name: "5f3a 91c2", claimedName: "Mum")
        let title = ConversationTitle.title(of: Sample.direct(with: Cast.cleo), directory: directory)
        #expect(title == "5f3a 91c2")
    }

    @Test func aConversationAboutASubjectIsCalledByItsPerson() {
        let about = Sample.direct(with: Cast.ana, about: Sample.subject("listing-42"))
        #expect(ConversationTitle.title(of: about, directory: directory) == "Ana")
    }

    @Test func aGroupIsCalledByItsGroupNameThenItsTitleThenItsMembers() {
        var directory = directory
        let titled = Sample.group("team", title: "Old title")
        let untitled = Sample.group("crew")
        directory.groups[titled.id] = InboxGroup(name: "Climbing", members: [Cast.ana, Cast.ben])
        #expect(ConversationTitle.title(of: titled, directory: directory) == "Climbing")
        directory.groups[titled.id] = InboxGroup(name: " ", members: [Cast.ana, Cast.ben])
        #expect(ConversationTitle.title(of: titled, directory: directory) == "Old title")
        directory.groups[titled.id] = nil
        #expect(ConversationTitle.title(of: titled, directory: directory) == "Old title")
        directory.groups[untitled.id] = InboxGroup(members: [Cast.ana, Cast.ben])
        let members = ConversationTitle.title(of: untitled, directory: directory)
        #expect(members == ["Ana", "Ben"].formatted(.list(type: .and)))
    }

    @Test func aGroupOfUpToFourIsCalledByEveryMember() {
        var directory = directory
        directory.addContact(Cast.cleo, named: "Cleo")
        directory.addContact(Cast.dev, named: "Dev")
        let crew = Sample.group("crew")
        directory.groups[crew.id] = InboxGroup(members: [Cast.ana, Cast.ben, Cast.cleo, Cast.dev])
        let title = ConversationTitle.title(of: crew, directory: directory, locale: Locale(identifier: "en_US"))
        #expect(title == "Ana, Ben, Cleo, and Dev")
    }

    @Test func pastFourNamesAGroupsTitleEndsWithHowManyOthers() {
        var directory = directory
        directory.addContact(Cast.cleo, named: "Cleo")
        directory.addContact(Cast.dev, named: "Dev")
        let crew = Sample.group("crew")
        let everyone = [Cast.ana, Cast.ben, Cast.cleo, Cast.dev, Cast.eve, Cast.fay]
        directory.groups[crew.id] = InboxGroup(members: everyone)
        let title = ConversationTitle.title(of: crew, directory: directory, locale: Locale(identifier: "en_US"))
        #expect(title == "Ana, Ben, Cleo, Dev, and 2 others")
        #expect(!title.contains(TestDirectory.strangerName(Cast.eve)))
    }

    @Test func aGroupNobodyNamedOrDescribedIsUntitled() {
        #expect(ConversationTitle.title(of: Sample.group("lost"), directory: directory) == "")
    }

    // MARK: Excerpts

    @Test func anExcerptIsOneTrimmedLine() {
        #expect(Excerpt.oneLine("  Hello\n\n  world \t ") == "Hello world")
        #expect(Excerpt.oneLine(" \n ") == nil)
        #expect(Excerpt.oneLine("") == nil)
    }

    @Test func anExcerptIsCutShortWithoutATrailingSpace() {
        let long = String(repeating: "a", count: Excerpt.maximumLength - 1) + " bcd"
        let line = Excerpt.oneLine(long)
        #expect(line == String(repeating: "a", count: Excerpt.maximumLength - 1))
        #expect(Excerpt.oneLine(String(repeating: "é", count: 500))?.count == Excerpt.maximumLength)
    }

    @Test func anExcerptKeepsWholeCharacters() {
        let family = "👩‍👩‍👧‍👦"
        let line = Excerpt.oneLine(String(repeating: family, count: 300))
        #expect(line?.count == Excerpt.maximumLength)
        #expect(line?.allSatisfy { String($0) == family } == true)
    }

    @Test func aLastItemShowsItsPreviewOnOneLineAtItsPlaceInHistory() {
        var message = Sample.outgoing("Hi\nthere", in: chat.id, status: .read, at: 30)
        message.historyDate = testStart.addingTimeInterval(45)
        let item = ThreadSummary.LastItem(message, preview: MessagePreview(message), author: nil)
        #expect(item == ThreadSummary.LastItem(
            kind: .text,
            excerpt: Text(verbatim: "Hi there"),
            date: testStart.addingTimeInterval(45),
            status: .read
        ))
    }

    @Test func someoneElsesMessageShowsNoTicks() {
        var message = Sample.incoming("Hi", in: chat.id, from: Cast.ana, at: 1)
        message.status = .delivered
        #expect(ThreadSummary.LastItem(message, preview: MessagePreview(message), author: nil).status == nil)
    }

    // MARK: Small values

    @Test func folderNamesAreCleanedAndCut() {
        #expect(InboxFolder.cleanedName("  Close \n friends ") == "Close friends")
        #expect(InboxFolder.cleanedName(" \t ") == nil)
        #expect(InboxFolder.cleanedName(String(repeating: "x", count: 99))?.count == InboxFolder.maximumNameLength)
    }

    @Test func aPolicyKeepsItsNumbersSensible() {
        let policy = InboxPolicy(maximumPinnedCount: -1, searchDelay: .seconds(-2), maximumMessageResults: -5)
        #expect(policy.maximumPinnedCount == 0)
        #expect(policy.searchDelay == .zero)
        #expect(policy.maximumMessageResults == 0)
        #expect(InboxPolicy() == InboxPolicy(
            standardFilters: [.all, .unread, .contacts, .groups],
            maximumPinnedCount: 3,
            hidesBlockedPeople: true
        ))
    }

    @Test func aPolicyKeepsItsNumbersAndFiltersSensibleWhenTheyreSetLater() {
        var policy = InboxPolicy()
        policy.maximumPinnedCount = -1
        policy.searchDelay = .seconds(-2)
        policy.maximumMessageResults = -5
        policy.standardFilters = [.groups, .requests, .groups, .folder(UUID()), .all]
        #expect(policy.maximumPinnedCount == 0)
        #expect(policy.searchDelay == .zero)
        #expect(policy.maximumMessageResults == 0)
        #expect(policy.standardFilters == [.groups, .all])
        policy.maximumPinnedCount = 5
        #expect(policy.maximumPinnedCount == 5)
    }

    @Test func aRowIsUnreadWithMessagesOrAMark() {
        let id = chat.id
        #expect(!InboxRow(id: id, summary: ThreadSummary(id: id.rawValue, title: "A")).isUnread)
        #expect(InboxRow(id: id, summary: ThreadSummary(id: id.rawValue, title: "A", unreadCount: 2)).isUnread)
        #expect(InboxRow(id: id, summary: ThreadSummary(id: id.rawValue, title: "A", isMarkedUnread: true)).isUnread)
        #expect(InboxRow(id: .group("g"), summary: ThreadSummary(id: "group:g", title: "G", isGroup: true)).isGroup)
    }
}
