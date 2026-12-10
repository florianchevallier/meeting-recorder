import Testing
import Foundation
@testable import MeetingRecorder

@Suite("RecordingLibrary")
struct RecordingLibraryTests {
    typealias F = CalendarFixtures

    private func entry(
        _ name: String, title: String? = nil, participants: [String] = [], transcript: String? = nil,
        live: String? = nil
    ) -> LibraryEntry {
        let event = F.event("e", F.date(10), F.date(11), attendees: participants.map { F.person($0) })
        return LibraryEntry(
            audio: URL(fileURLWithPath: "/R/" + name), date: nil, title: title, event: event,
            transcript: transcript, live: live)
    }

    @Test("Title from the filename, nil when untitled")
    func titleFromFilename() {
        #expect(RecordingLibrary.titleFromFilename("meeting_2026-09-22_10-00-00_Point hebdo.m4a") == "Point hebdo")
        #expect(RecordingLibrary.titleFromFilename("meeting_2026-09-22_10-00-00_J. Doe.m4a") == "J. Doe")
        #expect(RecordingLibrary.titleFromFilename("meeting_2026-09-22_10-00-00.m4a") == nil)
        #expect(RecordingLibrary.titleFromFilename("meeting_unified_2026-09-22_10-00-00.m4a") == nil)
        #expect(RecordingLibrary.titleFromFilename("meeting_unified_2026-09-22_10-00-00_Old.m4a") == "Old")
        #expect(RecordingLibrary.titleFromFilename("notes.m4a") == nil)
    }

    @Test("Load sorts by start date: pre-0.6 `meeting_unified_` names don't outrank newer recordings")
    func loadSortsByDate() {
        let names = [
            "meeting_unified_2026-07-08_09-09-09.m4a", "meeting_2026-09-23_10-00-00.m4a",
            "meeting_unified_2026-09-21_14-00-02.m4a", "meeting_2026-09-22_10-00-00.m4a",
        ]
        let loaded = RecordingLibrary.load(names.map { URL(fileURLWithPath: "/R/" + $0) })
        #expect(
            loaded.map(\.audio.lastPathComponent) == [
                "meeting_2026-09-23_10-00-00.m4a", "meeting_2026-09-22_10-00-00.m4a",
                "meeting_unified_2026-09-21_14-00-02.m4a", "meeting_unified_2026-07-08_09-09-09.m4a",
            ])
    }

    @Test("Load: event title beats filename, sidecar texts read, newest first")
    func load() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let older = directory.appendingPathComponent("meeting_2026-09-22_10-00-00_Old name.m4a")
        let newer = directory.appendingPathComponent("meeting_2026-09-23_10-00-00.m4a")
        let event = F.event("e", F.date(10), F.date(11), title: "Point hebdo", attendees: [F.person("Bob")])
        try MeetingMetadata(recordingStartedAt: F.date(10), event: event).write(nextTo: older)
        try "Bonjour".write(to: RecordingFiles(audio: older).transcriptText, atomically: true, encoding: .utf8)
        try "Salut".write(to: RecordingFiles(audio: newer).liveTranscript, atomically: true, encoding: .utf8)

        let entries = RecordingLibrary.load([older, newer])

        #expect(entries.map(\.audio) == [newer, older])
        #expect(entries[0].title == nil && entries[0].live == "Salut" && entries[0].transcript == nil)
        #expect(entries[1].title == "Point hebdo" && entries[1].participants.contains("Bob"))
        #expect(entries[1].transcript == "Bonjour" && entries[1].date != nil)
    }

    @Test("Every word must match somewhere, ignoring case and accents")
    func search() {
        let entries = [
            entry("a.m4a", title: "Point hebdo", transcript: "On parle du budget de l'équipe."),
            entry("b.m4a", title: "Rétro", participants: ["Alice Martin"], live: "Le déploiement a échoué"),
        ]
        #expect(RecordingLibrary.search(entries, query: "").count == 2)
        #expect(
            RecordingLibrary.search(entries, query: "EQUIPE budget").map(\.entry.audio.lastPathComponent) == ["a.m4a"])
        #expect(RecordingLibrary.search(entries, query: "retro alice").map(\.field) == [.title])
        #expect(RecordingLibrary.search(entries, query: "deploiement").map(\.field) == [.live])
        #expect(RecordingLibrary.search(entries, query: "budget alice").isEmpty)
    }

    @Test("Day titles: today, yesterday, then the date (year only when it differs)")
    func dayTitle() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 15)))
        let day = { (days: Int) in try #require(calendar.date(byAdding: .day, value: days, to: now)) }
        #expect(RecordingLibrary.dayTitle(try day(0), now: now, calendar: calendar) == L10n.libraryToday)
        #expect(RecordingLibrary.dayTitle(try day(-1), now: now, calendar: calendar) == L10n.libraryYesterday)
        #expect(!RecordingLibrary.dayTitle(try day(-3), now: now, calendar: calendar).contains("2026"))
        #expect(RecordingLibrary.dayTitle(try day(-400), now: now, calendar: calendar).contains("2025"))
    }

    @Test("Snippet surrounds the match on one line")
    func snippet() {
        let text = String(repeating: "a ", count: 60) + "budget\nvoté" + String(repeating: " b", count: 60)
        let snippet = RecordingLibrary.snippet(of: text, around: "BUDGET")
        #expect(snippet?.hasPrefix("…") == true && snippet?.hasSuffix("…") == true)
        #expect(snippet?.contains("budget voté") == true)
        #expect(RecordingLibrary.snippet(of: "court budget", around: "budget") == "court budget")
    }

    @Test("Snippet from the matching turn: speaker · time, then the text without Markdown")
    func turnSnippet() {
        let live = "**[00:18] Claire Martin** — On vote le budget demain.\n\n**[00:30] Moi** — D'accord."
        let hit = RecordingLibrary.search([entry("a.m4a", live: live)], query: "budget").first
        #expect(hit?.snippetLabel == "Claire Martin · 00:18")
        #expect(hit?.snippet == "On vote le budget demain.")
    }

    @Test("Participants' emails are searchable")
    func searchEmails() {
        let event = F.event("e", F.date(10), F.date(11), attendees: [F.person("Bob", email: "bob@acme.com")])
        let entries = [
            LibraryEntry(
                audio: URL(fileURLWithPath: "/R/a.m4a"), date: nil, title: "Point", event: event, transcript: nil,
                live: nil)
        ]
        #expect(RecordingLibrary.search(entries, query: "acme").count == 1)
    }

    @Test("Client: the library.json value, else the main external domain (not the user's, not webmail)")
    func client() {
        let people = [
            F.person("Me", email: "me@atecna.fr", me: true), F.person("Col", email: "col@atecna.fr"),
            F.person("Ann", email: "ann@acme.com"), F.person("Bea", email: "bea@acme.com"),
            F.person("Zed", email: "zed@beta.io"), F.person("Gil", email: "gil@gmail.com"),
        ]
        let event = F.event("e", F.date(10), F.date(11), attendees: people)
        let make = { (state: LibraryState) in
            LibraryEntry(
                audio: URL(fileURLWithPath: "/R/a.m4a"), date: nil, title: nil, event: event, transcript: nil,
                live: nil, state: state)
        }
        #expect(RecordingLibrary.client(of: make(LibraryState()), userDomain: nil) == "acme.com")
        #expect(RecordingLibrary.client(of: make(LibraryState(client: "Acme")), userDomain: nil) == "Acme")
        #expect(RecordingLibrary.client(of: entry("b.m4a", participants: ["Solo"]), userDomain: nil) == "example.com")
        #expect(RecordingLibrary.client(of: entry("c.m4a"), userDomain: nil) == nil)
        // An event without the user: their domain comes from the rest of the Library.
        let colleagues = entry("d.m4a", participants: ["Col"])  // col@example.com
        #expect(RecordingLibrary.client(of: colleagues, userDomain: nil) == "example.com")
        #expect(RecordingLibrary.userDomain([colleagues, make(LibraryState())]) == "atecna.fr")
        #expect(RecordingLibrary.client(of: colleagues, userDomain: "example.com") == nil)
        #expect(RecordingLibrary.clients([colleagues, make(LibraryState())]) == ["acme.com", "example.com"])
    }

    @Test("Series: event id before '@', else the folded title; at least two start dates")
    func series() {
        let event = { (id: String) in F.event(id, F.date(10), F.date(11), title: "Point hebdo") }
        let make = { (name: String, title: String, event: CalendarEvent?, day: Int) in
            LibraryEntry(
                audio: URL(fileURLWithPath: "/R/" + name), date: F.date(10, day: day), title: title, event: event,
                transcript: nil, live: nil)
        }
        let entries = [
            make("a.m4a", "Point hebdo", event("ABC@100"), 1), make("b.m4a", "Point hebdo", event("ABC@200"), 8),
            make("c.m4a", "Rétro  Q4", nil, 2), make("d.m4a", "retro q4", nil, 9), make("e.m4a", "Seul", nil, 3),
            // Two files of one recording (same start) aren't a series.
            make("f.m4a", "Split", nil, 4), make("g.m4a", "Split", nil, 4),
        ]
        #expect(RecordingLibrary.seriesKey(of: entries[0]) == "ABC")
        #expect(RecordingLibrary.seriesKey(of: entries[2]) == "retro q4")
        #expect(RecordingLibrary.series(entries).map(\.key) == ["ABC", "retro q4"])
        #expect(RecordingLibrary.filter(entries, .series("ABC")).count == 2)
    }

    @Test("Scopes: pinned, this week, to process")
    func scopes() throws {
        let calendar = F.calendar
        let now = F.date(15)  // Tuesday 22 September 2026
        let make = { (name: String, day: Int, transcript: String?, pinned: Bool) in
            LibraryEntry(
                audio: URL(fileURLWithPath: "/R/" + name), date: F.date(10, day: day), title: name,
                event: F.event("e", F.date(10), F.date(11)), transcript: transcript, live: nil,
                state: LibraryState(pinned: pinned))
        }
        let named = "[00:00] Alice: Bonjour"
        let noEvent = LibraryEntry(
            audio: URL(fileURLWithPath: "/R/e"), date: F.date(10, day: 8), title: "e", event: nil, transcript: named,
            live: nil)
        let entries = [
            make("a", 22, named, true), make("b", 21, nil, false), make("c", 10, "[00:00] Intervenant 2: Oui", false),
            make("d", 9, named, false), noEvent,
        ]
        let names = { (scope: LibraryScope) in
            RecordingLibrary.filter(entries, scope, now: now, calendar: calendar).map(\.audio.lastPathComponent)
        }
        #expect(names(.all).count == 5)
        #expect(names(.pinned) == ["a"])
        #expect(names(.thisWeek) == ["a", "b"])
        #expect(names(.toProcess) == ["b", "c"])
        #expect(RecordingLibrary.hasUnnamedSpeakers("[00:01] Speaker 3: Hi"))
        #expect(!RecordingLibrary.hasUnnamedSpeakers(named))
    }

    @Test("Notes: searched, open actions scoped and listed in order")
    func notesActions() {
        let make = { (name: String, notes: String?) in
            LibraryEntry(
                audio: URL(fileURLWithPath: "/R/" + name), date: nil, title: name, event: nil, transcript: nil,
                live: nil, notes: notes)
        }
        let entries = [
            make("a", "## Actions\n- [ ] Alice: draft the plan\n- [x] Bob: done"), make("b", "- [x] closed"),
            make("c", nil), make("d", "- [ ] Carol: call back"),
        ]
        #expect(RecordingLibrary.search(entries, query: "plan").map(\.field) == [.notes])
        #expect(RecordingLibrary.search(entries, query: "plan").first?.snippet?.contains("draft the plan") == true)
        #expect(RecordingLibrary.filter(entries, .openActions).map(\.title) == ["a", "d"])
        #expect(
            RecordingLibrary.openActions(entries).map { "\($0.entry.title ?? "") \($0.task.text)" } == [
                "a Alice: draft the plan", "d Carol: call back",
            ])
    }

    @Test("Last time: newest earlier recording of the series, else of the client; open actions of the group")
    func lastTime() {
        let acme = F.person("Ann", email: "ann@acme.com")
        let make = { (name: String, day: Int, id: String, title: String, notes: String?) in
            LibraryEntry(
                audio: URL(fileURLWithPath: "/R/" + name), date: F.date(10, day: day), title: title,
                event: F.event(id, F.date(10, day: day), F.date(11, day: day), title: title, attendees: [acme]),
                transcript: nil, live: nil, notes: notes)
        }
        let entries = [
            make("today", 22, "S@3", "Sync", nil),  // the meeting itself, already recording: not "last time"
            make("s2", 15, "S@2", "Sync", "- [ ] one\n- [x] two"), make("s1", 8, "S@1", "Sync", "- [ ] three"),
            make("other", 20, "O@1", "Workshop", "- [ ] four"),
        ]
        let next = F.event("S@3", F.date(10), F.date(11), title: "Sync", attendees: [acme])
        #expect(
            RecordingLibrary.lastTime(before: next, in: entries)
                == LastTime(audio: URL(fileURLWithPath: "/R/s2"), date: F.date(10, day: 15), openActions: 2))
        // A new meeting with the same client: the client's last recording, every open action of the client.
        let newOne = F.event("N@1", F.date(14), F.date(15), title: "Kick-off", attendees: [acme])
        #expect(
            RecordingLibrary.lastTime(before: newOne, in: entries)
                == LastTime(audio: URL(fileURLWithPath: "/R/today"), date: F.date(10), openActions: 3))
        // Started 5 min early: that recording is this meeting, not the last time.
        let early = make("early", 22, "S@3", "Sync", "- [ ] five")
        let earlyEntry = LibraryEntry(
            audio: early.audio, date: F.date(9, 55), title: "Sync", event: early.event, transcript: nil, live: nil,
            notes: early.notes)
        #expect(RecordingLibrary.lastTime(before: next, in: entries + [earlyEntry])?.audio.lastPathComponent == "s2")
        let stranger = F.event("X@1", F.date(14), F.date(15), title: "Coffee", attendees: [F.person("Zed")])
        #expect(RecordingLibrary.lastTime(before: stranger, in: entries) == nil)
    }

    @Test("library.json round trip; the default state leaves no file")
    func libraryState() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appendingPathComponent("meeting_2026-09-22_10-00-00.m4a")
        try LibraryState(pinned: true, client: "Acme").write(for: audio)
        #expect(LibraryState.read(for: audio) == LibraryState(pinned: true, client: "Acme"))
        #expect(RecordingLibrary.load([audio]).first?.state.pinned == true)
        try LibraryState().write(for: audio)
        #expect(!FileManager.default.fileExists(atPath: RecordingFiles(audio: audio).libraryState.path))
    }

    @Test("Titles and dates of the Library; speaker samples cut between words")
    func formats() throws {
        let date = F.date(23, 46)
        let untitled = LibraryEntry(
            audio: URL(fileURLWithPath: "/R/a.m4a"), date: date, title: nil, event: nil, transcript: nil, live: nil)
        #expect(
            LibraryFormat.title(untitled) == L10n.libraryRecordingAt(date.formatted(date: .omitted, time: .shortened)))
        #expect(LibraryFormat.title(entry("b.m4a", title: "Point")) == "Point")
        #expect(LibraryFormat.title(entry("c.m4a")) == L10n.calendarUntitledEvent)
        let thisYear = try #require(Calendar.current.date(bySetting: .hour, value: 9, of: .now))
        #expect(!LibraryFormat.longDate(thisYear).contains(String(Calendar.current.component(.year, from: .now))))
        #expect(LibraryFormat.longDate(F.date(10, day: 1).addingTimeInterval(-3 * 365 * 86_400)).contains("2023"))
        #expect(SpeakerNamesModel.excerpt("court") == "court")
        let long = String(repeating: "mot ", count: 60)
        let excerpt = SpeakerNamesModel.excerpt(long)
        #expect(excerpt.count <= 161 && excerpt.hasSuffix("mot…"))
    }
}
