import Testing
import Foundation
@testable import MeetingRecorder

@Suite("LibraryNotes")
struct LibraryNotesTests {
    private let notes = """
        # Weekly sync
        Some *context* here.

        ## Actions
        - [ ] Alice: send the draft (Friday)
          - [x] Bob: book the room
        * plain bullet
        3. numbered
        	- [ ] Tab: one level
        ```
        - [ ] not a task in code
        ```
        """

    @Test("Blocks: headings, paragraphs, bullets, nested tasks, blanks")
    func blocks() {
        #expect(
            LibraryNotes.blocks(notes) == [
                .heading(level: 1, text: "Weekly sync"), .paragraph("Some *context* here."), .blank,
                .heading(level: 2, text: "Actions"),
                .task(indent: 0, NoteTask(line: 4, text: "Alice: send the draft (Friday)", done: false)),
                .task(indent: 1, NoteTask(line: 5, text: "Bob: book the room", done: true)),
                .bullet(indent: 0, marker: nil, text: "plain bullet"),
                .bullet(indent: 0, marker: "3.", text: "numbered"),
                .task(indent: 1, NoteTask(line: 8, text: "Tab: one level", done: false)),
                .code("- [ ] not a task in code"),
            ])
        #expect(LibraryNotes.blocks("#nospace") == [.paragraph("#nospace")])
    }

    @Test("Tasks keep their line; CRLF files parse too")
    func tasks() {
        #expect(LibraryNotes.tasks(in: notes).map(\.line) == [4, 5, 8])
        #expect(
            LibraryNotes.tasks(in: "- [X] Done\r\n- [ ] Open\r\n") == [
                NoteTask(line: 0, text: "Done", done: true), NoteTask(line: 1, text: "Open", done: false),
            ])
        #expect(LibraryNotes.tasks(in: "- [] not a box\n-[ ] neither").isEmpty)
    }

    @Test("Toggling rewrites only the box, and refuses a task that moved")
    func toggling() throws {
        let task = try #require(LibraryNotes.tasks(in: notes).first)
        let toggled = try #require(LibraryNotes.toggling(task, in: notes))
        #expect(toggled == notes.replacingOccurrences(of: "- [ ] Alice", with: "- [x] Alice"))
        let back = try #require(LibraryNotes.tasks(in: toggled).first)
        #expect(LibraryNotes.toggling(back, in: toggled) == notes)
        #expect(LibraryNotes.toggling(task, in: "intro\n" + notes) == nil)
        #expect(LibraryNotes.toggling(NoteTask(line: 99, text: "x", done: false), in: notes) == nil)
    }

    @Test("Files: write, toggle on disk, a stale toggle writes nothing")
    func files() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appendingPathComponent("meeting_2026-09-22_10-00-00.m4a")
        try LibraryNotes.write(notes, for: audio)
        let task = try #require(LibraryNotes.tasks(in: notes).first)
        #expect(try LibraryNotes.toggle(task, for: audio))
        #expect(LibraryNotes.read(for: audio).flatMap { LibraryNotes.tasks(in: $0).first?.done } == true)
        #expect(try !LibraryNotes.toggle(task, for: audio))  // already checked: text matches, box doesn't
    }

    @Test("Editor conflict: only a different file on disk counts; VoiceOver text has no Markdown")
    func conflictAndPlainText() {
        #expect(!LibraryNotes.changedElsewhere(base: nil, onDisk: nil))
        #expect(!LibraryNotes.changedElsewhere(base: "a", onDisk: "a"))
        #expect(LibraryNotes.changedElsewhere(base: "a", onDisk: "a\n- [ ] new"))
        #expect(LibraryNotes.changedElsewhere(base: nil, onDisk: "written meanwhile"))
        #expect(LibraryNotes.changedElsewhere(base: "a", onDisk: nil))
        #expect(LibraryNotes.plainText("**Alice**: send `v2` [doc](https://example.com)") == "Alice: send v2 doc")
    }
}
