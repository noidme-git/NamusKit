import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitGroups
import NamusKitMessaging

extension InboxModel {
    // MARK: Reading the stores

    /// Reads the conversations, the contacts and the groups once, and makes the first rows.
    func loadFirstLists() async {
        do {
            content.summaries = try await service.loadSummaries()
            hasSummaries = true
        } catch {
            log.error("Couldn't list the conversations: \(error)")
        }
        if let contacts {
            do {
                content.people = People(try await contacts.snapshot())
            } catch {
                log.warning("Couldn't read the contacts, people show by their fingerprints for now: \(error)")
            }
        }
        if let groups {
            do {
                content.groups = InboxContent.groupsByID(try await groups.groups())
            } catch {
                log.warning("Couldn't read the groups, they show by their titles for now: \(error)")
            }
        }
        await checkReplies()
        await settle()
        log.info("Listed \(allRows.count) conversations")
    }

    /// Follows the message store's list of conversations, unless the start that asked was overtaken.
    func followSummaries(_ run: Int) async {
        let updates = await service.summaryUpdates()
        guard runID == run else { return }
        followTasks.append(Task { [weak self] in
            for await summaries in updates {
                guard let self else { return }
                await self.receive(summaries, run: run)
            }
        })
        log.debug("Following the list of conversations")
    }

    /// Follows the person's contacts, if the model has them and isn't following them already.
    func followContacts(_ run: Int) async {
        guard let contacts, !isFollowingContacts, runID == run else { return }
        isFollowingContacts = true
        let updates: AsyncStream<ContactStore.Snapshot>
        do {
            updates = try await contacts.updates()
        } catch {
            if runID == run {
                isFollowingContacts = false
            }
            log.warning("Couldn't follow the contacts, trying again with the next change: \(error)")
            return
        }
        guard runID == run else { return }
        followTasks.append(Task { [weak self] in
            for await snapshot in updates {
                guard let self else { return }
                await self.receive(snapshot)
            }
        })
        log.debug("Following the contacts")
    }

    /// Follows the person's groups, if the model has them and isn't following them already.
    func followGroups(_ run: Int) async {
        guard let groups, !isFollowingGroups, runID == run else { return }
        isFollowingGroups = true
        let updates: AsyncStream<[GroupState]>
        do {
            updates = try await groups.updates()
        } catch {
            if runID == run {
                isFollowingGroups = false
            }
            log.warning("Couldn't follow the groups, trying again with the next change: \(error)")
            return
        }
        guard runID == run else { return }
        followTasks.append(Task { [weak self] in
            for await states in updates {
                guard let self else { return }
                self.content.groups = InboxContent.groupsByID(states)
                self.log.debug("The groups changed: \(states.count) groups")
                self.rebuild()
            }
        })
        log.debug("Following the groups")
    }

    /// Takes in a new list of conversations from the message store, and follows what couldn't be followed before.
    func receive(_ summaries: [ConversationSummary], run: Int) async {
        content.summaries = summaries
        hasSummaries = true
        log.debug("The list of conversations changed: \(summaries.count) conversations")
        await checkReplies()
        await loadPreferencesIfNeeded()
        await settle()
        await followContacts(run)
        await followGroups(run)
    }

    /// Takes in the contacts as they are now: who is named, a contact, or blocked.
    func receive(_ snapshot: ContactStore.Snapshot) async {
        content.people = People(snapshot)
        log.debug("The contacts changed: \(snapshot.contacts.count) contacts")
        await settle()
    }

    /// Finds which unread group conversations have a reply to one of the person's messages, for those that changed.
    /// In a conversation with one person every message is to them, so none is marked there.
    func checkReplies() async {
        let changed = replies.conversationsToCheck(in: content.summaries.filter { $0.id.kind == .group })
        guard !changed.isEmpty else {
            content.replies = replies.conversationsWithReplies
            return
        }
        for summary in changed {
            do {
                let recent = try await service.loadMessages(
                    in: summary.id,
                    limit: ReplyTracker.window(for: summary.unreadCount)
                )
                let unread = ReplyTracker.unread(in: recent)
                let quoted = Set(unread.compactMap(\.inReplyTo))
                let quotedMessages = quoted.isEmpty ? [] : try await service.loadMessages(quoted)
                replies.record(
                    ReplyTracker.repliesToYou(unread: unread, quoted: quotedMessages, in: summary.id),
                    for: summary
                )
            } catch {
                log.warning("Couldn't look for replies to the person in \(redacted: summary.id): \(error)")
            }
        }
        content.replies = replies.conversationsWithReplies
        log.debug("""
            Looked for replies to the person in \(changed.count) conversations: \(content.replies.count) have them
            """)
    }

    // MARK: Making the rows

    /// Matches the preferences with what the stores hold now, saves them when that changed them, and makes the rows
    /// again: saved before it's shown, so what the person sees is what's kept.
    func settle() async {
        reconcilePreferences()
        if needsSave {
            await savePreferences()
        }
        rebuild()
    }

    /// Makes the rows again from the content, and everything shown from them.
    func rebuild() {
        let made = content.rows(policy: policy, making: making)
        if made != allRows {
            allRows = made
        }
        let madeFolders = content.preferences.folders
        if madeFolders != folders {
            folders = madeFolders
        }
        if case .folder(let id) = filter, !folders.contains(where: { $0.id == id }) {
            log.notice("The folder shown, \(redacted: id), is gone: showing all")
            filter = .all
        }
        showRows()
        let badge = InboxCounts.badgeCount(of: allRows)
        if badge != badgeCount {
            badgeCount = badge
        }
        refreshSearchResults()
        noteGroupsWithoutGroups()
    }

    /// Makes one conversation's row again, as after something only it shows changed, such as its presence or its
    /// draft: its place, the badge and what a search matches stay as they are.
    func rebuildRow(_ id: Conversation.ID) {
        guard let summary = content.summaries.first(where: { $0.id == id }),
              let position = allRows.firstIndex(where: { $0.id == id })
        else { return }
        let row = content.row(for: summary, making: making)
        guard row != allRows[position] else { return }
        allRows[position] = row
        if let shown = rows.firstIndex(where: { $0.id == id }) {
            rows[shown] = row
        }
        var results = searchResults
        results.replaceRow(row)
        if results != searchResults {
            searchResults = results
        }
    }

    /// Shows the rows of the filter.
    func showRows() {
        let shown = rows(matching: filter)
        if shown != rows {
            rows = shown
        }
    }

    /// Patches one conversation's summary, as after an action the store will confirm. The caller makes the rows again.
    func patchSummary(_ id: Conversation.ID, _ change: (inout ConversationSummary) -> Void) {
        guard let index = content.summaries.firstIndex(where: { $0.id == id }) else { return }
        change(&content.summaries[index])
    }

    /// Notes, when it changes, how many group conversations match no group of the person's, and so show by their
    /// titles or members: a sign the app keys its groups' conversations other than `groupID` reads them.
    private func noteGroupsWithoutGroups() {
        guard groups != nil else { return }
        let count = content.groupConversationsWithoutGroups(making)
        guard count != unmatchedGroupCount else { return }
        unmatchedGroupCount = count
        log.debug("\(count) group conversations match no group, so they show by their titles or members")
    }

    // MARK: Preferences

    /// Reads the preferences file, if it isn't read yet, joining a read under way.
    ///
    /// A read joined may have begun before the file could be read, as while the device was still locked; when it
    /// didn't read the file, another read begins, so whatever the caller does next comes after a read that began after
    /// it asked.
    func loadPreferencesIfNeeded() async {
        if let preferencesLoad {
            await preferencesLoad.value
        }
        guard !preferencesAreLoaded else { return }
        if let preferencesLoad {
            // Begun by another caller after the read joined above ended: it's as late as one begun here.
            await preferencesLoad.value
            return
        }
        let load = Task {
            await self.readPreferences()
            self.preferencesLoad = nil
        }
        preferencesLoad = load
        await load.value
    }

    /// Reads the file once, makes on what it holds the changes made before, and saves the result.
    private func readPreferences() async {
        let generation = preferencesGeneration
        let reading = await preferenceStore.load()
        guard generation == preferencesGeneration else {
            log.debug("Dropped the preferences read before a data wipe")
            return
        }
        guard case .loaded(var saved) = reading, !preferencesAreLoaded else { return }
        let changeCount = unloadedChanges.count
        for change in unloadedChanges {
            change(&saved)
        }
        unloadedChanges = []
        preferencesAreLoaded = true
        content.preferences = saved
        log.debug("Took in the saved preferences, with \(changeCount) changes made before they could be read")
        if changeCount > 0 {
            needsSave = true
        }
        reconcilePreferences()
        if needsSave {
            await writePreferences()
        }
        rebuild()
    }

    /// Changes the preferences, and the rows; until the file is read, keeps the change to make again on what it holds.
    func changePreferences(_ change: @escaping (inout InboxPreferences) -> Void) {
        editPreferences(change)
        rebuild()
    }

    /// Changes the preferences without making the rows again, for a caller that makes them once after several
    /// changes.
    func editPreferences(_ change: @escaping (inout InboxPreferences) -> Void) {
        change(&content.preferences)
        if !preferencesAreLoaded {
            unloadedChanges.append(change)
        }
        needsSave = true
    }

    /// Saves the preferences, once the file is read.
    func savePreferences() async {
        await loadPreferencesIfNeeded()
        await writePreferences()
    }

    /// Hands the preferences to the file, if they're read and changed since they were last saved.
    private func writePreferences() async {
        guard preferencesAreLoaded, needsSave else { return }
        preferenceRevision += 1
        needsSave = false
        let isSaved = await preferenceStore.save(content.preferences, revision: preferenceRevision)
        if !isSaved {
            needsSave = true
        }
    }

    /// Applies the preferences' rules to what the stores hold now, once the store's list and the file are both read,
    /// so a list that couldn't be read never clears the person's pins:
    ///
    /// - What's kept about conversations that are gone is forgotten.
    /// - An archived conversation loses its pin, wherever it was archived.
    /// - The main list shows at most ``InboxPolicy/maximumPinnedCount`` pins, the latest pinned, as after someone
    ///   pinned is unblocked, or pins made before the file could be read join those it holds.
    func reconcilePreferences() {
        guard hasSummaries, preferencesAreLoaded else { return }
        var preferences = content.preferences
        let isForgotten = preferences.keepOnly(Set(content.summaries.map(\.id)))
        let archived = Set(content.summaries.filter(\.conversation.isArchived).map(\.id))
        let unpinnedArchived = preferences.unpin(archived)
        let mainList = Set(content.summaries.filter { content.isInMainList($0, policy: policy) }.map(\.id))
        let trimmed = preferences.keepPins(atMost: policy.maximumPinnedCount, among: mainList)
        guard preferences != content.preferences else { return }
        content.preferences = preferences
        needsSave = true
        if isForgotten {
            log.debug("Forgot the preferences of conversations that are gone")
        }
        if !unpinnedArchived.isEmpty {
            log.debug("Took the pins off \(unpinnedArchived.count) archived conversations")
        }
        if !trimmed.isEmpty {
            log.notice("""
                Took the pins off \(trimmed.count) conversations past the limit of \(policy.maximumPinnedCount), \
                keeping the latest pinned
                """)
        }
    }

    /// Forgets every preference, here and in changes waiting for the file, and the drafts, presences, replies,
    /// selection and search the model holds, as a data wipe does. A read of the file under way is dropped: the wipe
    /// removes the file.
    ///
    /// - Returns: The last revision made before: the file refuses saves of it or earlier ones still on their way.
    func forgetPreferences() -> Int {
        preferencesGeneration &+= 1
        content.preferences = InboxPreferences()
        unloadedChanges = []
        preferencesAreLoaded = true
        needsSave = false
        content.drafts = [:]
        content.presences = [:]
        replies = ReplyTracker()
        content.replies = []
        selection = nil
        searchText = ""
        searchResults = InboxSearchResults()
        rebuild()
        log.info("Forgot the inbox's preferences, and the drafts, presences and search it held")
        return preferenceRevision
    }
}
