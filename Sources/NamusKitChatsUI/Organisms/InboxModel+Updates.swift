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
            content.summaries = try await store.loadSummaries(includingArchived: true)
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
                content.groups = InboxContent.groupsByKey(try await groups.groups())
            } catch {
                log.warning("Couldn't read the groups, they show by their titles for now: \(error)")
            }
        }
        await checkReplies()
        reconcilePreferences()
        rebuild()
        log.info("Listed \(allRows.count) conversations")
    }

    /// Follows the message store's list of conversations.
    func followSummaries() async {
        let updates = await store.summaryUpdates(includingArchived: true)
        guard isStarted else { return }
        followTasks.append(Task { [weak self] in
            for await summaries in updates {
                guard let self else { return }
                await self.receive(summaries)
            }
        })
        log.debug("Following the list of conversations")
    }

    /// Follows the person's contacts, if the model has them and isn't following them already.
    func followContacts() async {
        guard let contacts, !isFollowingContacts else { return }
        isFollowingContacts = true
        let updates: AsyncStream<ContactStore.Snapshot>
        do {
            updates = try await contacts.updates()
        } catch {
            isFollowingContacts = false
            log.warning("Couldn't follow the contacts, trying again with the next change: \(error)")
            return
        }
        guard isStarted else { return }
        followTasks.append(Task { [weak self] in
            for await snapshot in updates {
                guard let self else { return }
                self.content.people = People(snapshot)
                self.log.debug("The contacts changed: \(snapshot.contacts.count) contacts")
                self.rebuild()
            }
        })
        log.debug("Following the contacts")
    }

    /// Follows the person's groups, if the model has them and isn't following them already.
    func followGroups() async {
        guard let groups, !isFollowingGroups else { return }
        isFollowingGroups = true
        let updates: AsyncStream<[GroupState]>
        do {
            updates = try await groups.updates()
        } catch {
            isFollowingGroups = false
            log.warning("Couldn't follow the groups, trying again with the next change: \(error)")
            return
        }
        guard isStarted else { return }
        followTasks.append(Task { [weak self] in
            for await states in updates {
                guard let self else { return }
                self.content.groups = InboxContent.groupsByKey(states)
                self.log.debug("The groups changed: \(states.count) groups")
                self.rebuild()
            }
        })
        log.debug("Following the groups")
    }

    /// Takes in a new list of conversations from the message store.
    func receive(_ summaries: [ConversationSummary]) async {
        content.summaries = summaries
        hasSummaries = true
        receivedListCount += 1
        log.debug("The list of conversations changed: \(summaries.count) conversations")
        await checkReplies()
        await loadPreferencesIfNeeded()
        reconcilePreferences()
        // Saved before it's shown, so what the person sees is what's kept.
        if needsSave {
            await savePreferences()
        }
        rebuild()
        await followContacts()
        await followGroups()
        if content.preferences.muteEnds.values.contains(where: { $0 <= now() }) {
            await endDueMutes()
        }
    }

    /// Finds which unread conversations have a reply to one of the person's messages, for those that changed.
    func checkReplies() async {
        let changed = replies.conversationsToCheck(in: content.summaries)
        guard !changed.isEmpty else {
            content.replies = replies.conversationsWithReplies
            return
        }
        for summary in changed {
            do {
                let recent = try await store.loadMessages(
                    in: summary.id,
                    limit: ReplyTracker.window(for: summary.unreadCount)
                )
                let unread = ReplyTracker.unread(in: recent)
                let quoted = Set(unread.compactMap(\.inReplyTo))
                let quotedMessages = quoted.isEmpty ? [] : try await store.loadMessages(quoted)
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

    /// Makes the rows again from the content, and everything shown from them.
    func rebuild() {
        let made = content.rows(policy: policy, preview: preview, image: image)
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
    }

    /// Shows the rows of the filter.
    func showRows() {
        let shown = rows(matching: filter)
        if shown != rows {
            rows = shown
        }
    }

    /// Patches one conversation's summary, as after an action the store will confirm, and makes the rows again.
    func patchSummary(_ id: Conversation.ID, _ change: (inout ConversationSummary) -> Void) {
        guard let index = content.summaries.firstIndex(where: { $0.id == id }) else { return }
        change(&content.summaries[index])
        rebuild()
    }

    // MARK: Preferences

    /// Reads the preferences file, if it isn't read yet, and makes again on what it holds the changes made before.
    func loadPreferencesIfNeeded() async {
        guard !preferencesAreLoaded, !isLoadingPreferences else { return }
        isLoadingPreferences = true
        let reading = await preferenceStore.load()
        isLoadingPreferences = false
        guard case .loaded(var saved) = reading, !preferencesAreLoaded else { return }
        let changeCount = unloadedChanges.count
        for change in unloadedChanges {
            change(&saved)
        }
        unloadedChanges = []
        preferencesAreLoaded = true
        content.preferences = saved
        log.debug("Took in the saved preferences, with \(changeCount) changes made before they could be read")
        reconcilePreferences()
        // Saved before it's shown, so what the person sees is what's kept.
        if changeCount > 0 {
            needsSave = true
            await savePreferences()
        }
        rebuild()
        armMuteTimer()
    }

    /// Changes the preferences, and the rows; until the file is read, keeps the change to make again on what it holds.
    func changePreferences(_ change: @escaping (inout InboxPreferences) -> Void) {
        change(&content.preferences)
        if !preferencesAreLoaded {
            unloadedChanges.append(change)
        }
        needsSave = true
        rebuild()
    }

    /// Saves the preferences, once the file is read.
    func savePreferences() async {
        await loadPreferencesIfNeeded()
        guard preferencesAreLoaded, needsSave else { return }
        preferenceRevision += 1
        needsSave = false
        let isSaved = await preferenceStore.save(content.preferences, revision: preferenceRevision)
        if !isSaved {
            needsSave = true
        }
    }

    /// Forgets what the preferences say about conversations that are gone, and mute ends of conversations unmuted
    /// elsewhere. Only once the store's list and the file are both read, so a list that couldn't be read never
    /// clears the person's pins.
    ///
    /// A mute set here is checked from the second list after it: the store may have made the first before it saved
    /// the mute, and that list would show the conversation unmuted.
    func reconcilePreferences() {
        guard hasSummaries, preferencesAreLoaded else { return }
        let existing = Set(content.summaries.map(\.id))
        let unmuted = content.summaries
            .filter { summary in
                !summary.conversation.isMuted
                    && muteEndListCounts[summary.id].map { receivedListCount >= $0 + 2 } ?? true
            }
            .map(\.id)
        var preferences = content.preferences
        let isForgotten = preferences.keepOnly(existing)
        let isUnmuted = preferences.forgetMuteEnds(of: unmuted)
        guard isForgotten || isUnmuted else { return }
        content.preferences = preferences
        muteEndListCounts = muteEndListCounts.filter { preferences.muteEnds[$0.key] != nil }
        needsSave = true
        log.debug("""
            Forgot the preferences of conversations gone \(isForgotten), and mute ends of conversations unmuted \
            elsewhere \(isUnmuted)
            """)
        armMuteTimer()
    }

    /// Forgets every preference, here and in changes waiting for the file, as a data wipe does.
    ///
    /// - Returns: The last revision made before: the file refuses saves of it or earlier ones still on their way.
    func forgetPreferences() -> Int {
        content.preferences = InboxPreferences()
        unloadedChanges = []
        muteEndListCounts = [:]
        needsSave = false
        muteTask?.cancel()
        muteTask = nil
        rebuild()
        log.info("Forgot the inbox's preferences")
        return preferenceRevision
    }

    // MARK: Mutes that end

    /// Waits for the next mute set for a while to end, on the model's clock.
    func armMuteTimer() {
        muteTask?.cancel()
        muteTask = nil
        let date = now()
        guard isStarted, let next = content.preferences.muteEnds.values.filter({ $0 > date }).min() else { return }
        let wait = Duration.seconds(next.timeIntervalSince(date))
        // Measured from now, so a task that starts late still wakes when the mute ends.
        let stopwatch = stopwatch
        let deadline = stopwatch.elapsed + wait
        muteTask = Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.endDueMutes()
        }
        log.debug("The next mute ends in \(wait)")
    }

    /// Unmutes the conversations whose mutes have ended, and waits for the next.
    ///
    /// A conversation the store couldn't unmute keeps its end, and is tried again with the next change to the list.
    func endDueMutes() async {
        let date = now()
        let due = content.preferences.muteEnds.filter { $0.value <= date }.map(\.key)
        var ended: [Conversation.ID] = []
        for id in due {
            do throws(InboxError) {
                try await updateConversation(id, doing: "unmute") { $0.isMuted = false }
                ended.append(id)
                log.info("The mute of \(redacted: id) ended")
            } catch .conversationNotFound {
                ended.append(id)
            } catch {
                // Logged as it failed; the end stays, to try again.
            }
        }
        if !ended.isEmpty {
            let endedIDs = ended
            changePreferences { preferences in
                for id in endedIDs {
                    preferences.setMuteEnd(nil, for: id)
                }
            }
            await savePreferences()
        }
        armMuteTimer()
    }
}
