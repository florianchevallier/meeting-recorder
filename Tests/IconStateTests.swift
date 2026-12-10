import Foundation
import Testing
@testable import MeetingRecorder

@Suite("IconState")
struct IconStateTests {
    private func state(
        stopping: Bool = false, recovering: Bool = false, recording: Bool = false, transcribing: Bool = false,
        teams: Bool = false
    ) -> IconState {
        IconState(
            isStopping: stopping, isRecovering: recovering, isRecording: recording, isTranscribing: transcribing,
            isTeamsMeetingDetected: teams)
    }

    @Test("Finishing > recovering > recording > Teams > transcribing > ready")
    func priority() {
        #expect(state(stopping: true, recovering: true, recording: true, transcribing: true, teams: true) == .finishing)
        #expect(state(recovering: true, recording: true, transcribing: true, teams: true) == .recovering)
        #expect(state(recording: true, transcribing: true, teams: true) == .recording)
        #expect(state(transcribing: true, teams: true) == .teamsDetected)
        #expect(state(transcribing: true) == .transcribing)
        #expect(state() == .ready)
    }

    @Test("Every state has a distinct symbol; only the recording dot (and its reconnecting badge) is colored")
    func symbols() {
        let names = IconState.allCases.map(\.symbolName)
        #expect(Set(names).count == names.count)
        #expect(IconState.allCases.filter { !$0.isTemplate } == [.recording, .recovering])
    }

    @Test("Elapsed time is mm:ss, then h:mm:ss")
    func elapsed() {
        #expect(ElapsedTime.format(-3) == "00:00")
        #expect(ElapsedTime.format(65.9) == "01:05")
        #expect(ElapsedTime.format(3 * 3600 + 62) == "3:01:02")
    }
}

@Suite("Popover text")
struct PopoverTextTests {
    @Test("The now row's detail is the time range, then the participant count when the calendar knows one")
    func nowRowDetail() {
        let start = CalendarFixtures.date(23, 53)
        let end = CalendarFixtures.date(0, 23, day: 23)
        let solo = CalendarFixtures.event("solo", start, end)
        let team = CalendarFixtures.event(
            "team", start, end, organizer: CalendarFixtures.person("Ana", me: true),
            attendees: [CalendarFixtures.person("Bob"), CalendarFixtures.person("Cy")])
        let range =
            start.formatted(date: .omitted, time: .shortened) + " – "
            + end.formatted(date: .omitted, time: .shortened)
        #expect(NowRowText.detail(of: solo) == range)
        #expect(NowRowText.detail(of: team) == "\(range) · \(L10n.calendarParticipants(3))")
    }

    @Test("Without a meeting the title says what's going on")
    func nowRowTitle() {
        let now = CalendarFixtures.date(10)
        func title(recording: Bool = false, teams: Bool = false) -> String {
            NowRowText.title(event: nil, now: now, isRecording: recording, isTeamsDetected: teams)
        }
        #expect(title() == L10n.menuNoMeeting)
        #expect(title(teams: true) == L10n.statusTeamsDetected)
        #expect(title(recording: true, teams: true) == L10n.menuNewRecording)
        let daily = CalendarFixtures.event("Daily", CalendarFixtures.date(10, 4), CalendarFixtures.date(10, 15))
        #expect(
            NowRowText.title(event: daily, now: now, isRecording: false, isTeamsDetected: true)
                == L10n.menuStartsIn("Daily", 4))
        #expect(NowRowText.title(event: daily, now: now, isRecording: true, isTeamsDetected: false) == "Daily")
    }

    @Test("A transcription names its recording by title, else by start date")
    func recordingName() {
        #expect(TranscriptionMenuSection.recordingName(CalendarFixtures.recording(10, 0, title: "Comité")) == "Comité")
        let untitled = TranscriptionMenuSection.recordingName(CalendarFixtures.recording(10, 0))
        #expect(!untitled.hasPrefix("meeting"))
        #expect(TranscriptionMenuSection.recordingName(URL(fileURLWithPath: "/tmp/notes.m4a")) == "notes")
    }
}

@Suite("RecordingBlocker")
struct RecordingBlockerTests {
    @Test("A denied microphone, then a denied system audio, blocks; not-asked-yet does not")
    func blocker() {
        #expect(RecordingBlocker.permission(microphone: .denied, systemAudio: .denied) == .microphone)
        #expect(RecordingBlocker.permission(microphone: .granted, systemAudio: .denied) == .systemAudio)
        #expect(RecordingBlocker.permission(microphone: .notDetermined, systemAudio: .unknownUntilFirstUse) == nil)
    }

    @Test("Only errors fixed in the privacy settings count as permission errors")
    func permissionErrors() {
        #expect(RecordingError(message: "", remedy: .openPrivacySettings(.microphone)).isPermission)
        #expect(!RecordingError(message: "", remedy: .openFolder(URL(fileURLWithPath: "/tmp"))).isPermission)
        #expect(!RecordingError(message: "").isPermission)
    }
}
