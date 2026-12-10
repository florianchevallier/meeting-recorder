import Foundation

/// Strings of the Library window (keys in `Localizable.strings`, checked by `L10nParityTests`).
extension L10n {
    static let actionLibrary = "action.library".localized
    static let libraryWindowTitle = "library.window.title".localized
    static let librarySearchPrompt = "library.search.prompt".localized
    static let libraryEmpty = "library.empty".localized
    static let libraryNoSelection = "library.no_selection".localized
    static let libraryTabTranscript = "library.tab.transcript".localized
    static let libraryTabLive = "library.tab.live".localized
    static let libraryTabParticipants = "library.tab.participants".localized
    static let libraryCopy = "library.copy".localized
    static let libraryCopyTranscript = "library.copy_transcript".localized
    static let libraryRename = "library.rename".localized
    static let libraryRenamePlaceholder = "library.rename.placeholder".localized
    static let libraryCancel = "library.cancel".localized
    static let libraryLinkEvent = "library.link_event".localized
    static let libraryLinkEventNone = "library.link_event.none".localized
    static let libraryParticipantsEmpty = "library.participants.empty".localized
    static let libraryParticipantsHint = "library.participants.hint".localized
    static let libraryParticipantRemove = "library.participant.remove".localized
    static let libraryParticipantOrganizer = "library.participant.organizer".localized
    static let libraryParticipantMe = "library.participant.me".localized
    static let libraryParticipantAccepted = "library.participant.accepted".localized
    static let libraryParticipantTentative = "library.participant.tentative".localized
    static let libraryParticipantPending = "library.participant.pending".localized
    static func libraryErrorNameTaken(_ name: String) -> String {
        L10n.string("library.error.name_taken", name)
    }
    static let libraryToday = "library.today".localized
    static let libraryYesterday = "library.yesterday".localized
    static let libraryLoading = "library.loading".localized
    static let libraryEmptyHelp = "library.empty.help".localized
    static let libraryNotTranscribed = "library.not_transcribed".localized
    static let libraryMore = "library.more".localized
    static let libraryPlay = "library.play".localized
    static let libraryPause = "library.pause".localized
    static let libraryPosition = "library.position".localized
    static let librarySpeed = "library.speed".localized
    static let libraryPlayFromHere = "library.play_from_here".localized
    static let libraryMatchPrevious = "library.match.previous".localized
    static let libraryMatchNext = "library.match.next".localized
    static let libraryRenameHint = "library.rename.hint".localized
    static let speakersPlaySample = "speakers.play_sample".localized
    static func libraryMatchCount(_ index: Int, _ count: Int) -> String {
        L10n.string("library.match.count", index, count)
    }
    static let libraryOpenRecording = "library.open_recording".localized
    static let libraryScopeAll = "library.scope.all".localized
    static let libraryScopePinned = "library.scope.pinned".localized
    static let libraryScopeThisWeek = "library.scope.this_week".localized
    static let libraryScopeToProcess = "library.scope.to_process".localized
    static let libraryScopeToProcessHelp = "library.scope.to_process.help".localized
    static let librarySectionClients = "library.section.clients".localized
    static let librarySectionSeries = "library.section.series".localized
    static let libraryScopeEmpty = "library.scope.empty".localized
    static let libraryPin = "library.pin".localized
    static let libraryUnpin = "library.unpin".localized
    static let libraryClientAction = "library.client.action".localized
    static let libraryClientHelp = "library.client.help".localized
    static let libraryClientPlaceholder = "library.client.placeholder".localized
    static let libraryClientSave = "library.client.save".localized
    static func libraryRecordingAt(_ time: String) -> String {
        L10n.string("library.recording_at", time)
    }
    static func libraryParticipantCount(_ count: Int) -> String {
        count > 1
            ? "library.participants.count.other".localized(count) : "library.participants.count.one".localized(count)
    }
    static func speakersSample(_ text: String) -> String {
        L10n.string("speakers.sample", text)
    }
    static func libraryParticipantRemoveConfirm(_ name: String) -> String {
        L10n.string("library.participant.remove.confirm", name)
    }
    static let libraryTabNotes = "library.tab.notes".localized
    static let libraryNotesEdit = "library.notes.edit".localized
    static let libraryNotesDone = "library.notes.done".localized
    static let libraryNotesEmpty = "library.notes.empty".localized
    static let libraryNotesEmptyHelp = "library.notes.empty.help".localized
    static let libraryNotesWrite = "library.notes.write".localized
    static let libraryNotesAssistant = "library.notes.assistant".localized
    static let libraryScopeOpenActions = "library.scope.open_actions".localized
    static let libraryNotesDiscard = "library.notes.discard".localized
    static let libraryNotesDiscardConfirm = "library.notes.discard.confirm".localized
    static let libraryNotesChanged = "library.notes.changed".localized
    static let libraryNotesChangedHelp = "library.notes.changed.help".localized
    static let libraryNotesReplace = "library.notes.replace".localized
    /// "Last time: 3 Dec · 2 open actions" under an upcoming meeting of the popover.
    static func calendarLastTime(_ last: LastTime) -> String {
        let date = L10n.string("calendar.last_time", last.date.formatted(date: .abbreviated, time: .omitted))
        guard last.openActions > 0 else { return date }
        let actions =
            last.openActions > 1
            ? "calendar.last_time.actions.other".localized(last.openActions)
            : "calendar.last_time.actions.one".localized(last.openActions)
        return date + " · " + actions
    }
}
