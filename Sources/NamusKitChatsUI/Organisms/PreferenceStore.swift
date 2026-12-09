import Foundation
import NamusKitCore

/// Keeps an inbox's preferences in one file of a file store, and never writes over a file it couldn't read.
///
/// Until the file has been read, as while the device is locked and the file is protected, or when a newer version of
/// the kit wrote it, nothing is saved: a save would replace the pins and folders the person has with the few changes
/// made since. An ``InboxModel`` keeps such changes and makes them again on what the file holds once it's read. A
/// file that isn't preferences at all is replaced, so the person can pin again.
///
/// Saves carry a revision, and one older than the last saved is skipped, so saves that arrive out of order never
/// put back an older state.
actor PreferenceStore {
    /// What reading the file gave.
    enum Reading: Sendable, Equatable {
        /// The preferences the file holds; empty when there's no file yet, or it held something else.
        case loaded(InboxPreferences)
        /// The file can't be read now, or a newer version wrote it.
        case unavailable
    }

    private let files: any FileStore
    private let path: String
    private let log: Log
    /// Whether the file was read, so saving can't lose what it held.
    private var isReadable = false
    /// The revision of the preferences last saved.
    private var savedRevision = 0

    /// Creates a store on the file at `path` in `files`.
    init(files: any FileStore, path: String, log: Log) {
        self.files = files
        self.path = path
        var log = log
        log.category = "chats-ui.preferences"
        self.log = log
    }

    /// Reads the file.
    func load() -> Reading {
        let data: Data?
        do {
            data = try files.load(path)
        } catch {
            log.warning("Couldn't read the inbox's preferences, changes wait until they can be: \(error)")
            return .unavailable
        }
        guard let data else {
            isReadable = true
            log.debug("No inbox preferences are saved yet")
            return .loaded(InboxPreferences())
        }
        do throws(InboxPreferences.DecodingFailure) {
            let preferences = try InboxPreferences.decoded(from: data)
            isReadable = true
            log.debug("""
                Read the inbox's preferences: \(preferences.pins.count) pins, \(preferences.unreadMarks.count) \
                unread marks, \(preferences.muteEnds.count) mute ends, \(preferences.folders.count) folders
                """)
            return .loaded(preferences)
        } catch .newerVersion {
            log.warning("A newer version saved the inbox's preferences: they stay as they are, and changes stay here")
            return .unavailable
        } catch {
            isReadable = true
            log.error("The inbox's preferences file holds something else: it's replaced with the next change")
            return .loaded(InboxPreferences())
        }
    }

    /// Saves `preferences` as revision `revision`, unless the file wasn't read or a later revision is saved already.
    ///
    /// - Returns: Whether the preferences are saved, or a later revision is; false when they still need saving.
    func save(_ preferences: InboxPreferences, revision: Int) -> Bool {
        guard isReadable else {
            log.debug("Didn't save the inbox's preferences: the file wasn't read")
            return false
        }
        guard revision > savedRevision else {
            log.debug("Skipped saving revision \(revision) of the inbox's preferences: \(savedRevision) is saved")
            return true
        }
        do {
            try files.save(preferences.encoded(), to: path)
        } catch {
            log.warning("Couldn't save the inbox's preferences, they're kept to save again: \(error)")
            return false
        }
        savedRevision = revision
        log.debug("Saved revision \(revision) of the inbox's preferences")
        return true
    }

    /// Removes the file, as a data wipe does.
    func removeAll() throws {
        do {
            try files.remove(path)
        } catch {
            log.error("Couldn't remove the inbox's preferences: \(error)")
            throw error
        }
        isReadable = true
        log.info("Removed the inbox's preferences")
    }
}
