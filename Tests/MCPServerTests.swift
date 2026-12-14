import Testing
import Foundation
@testable import MeetingRecorder

@Suite("MCPServer")
struct MCPServerTests {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A stand-in Trash: moves the file into `folder`.
    private static func moving(to folder: URL) -> @Sendable (URL) throws -> Void {
        { try FileManager.default.moveItem(at: $0, to: folder.appendingPathComponent($0.lastPathComponent)) }
    }

    private func rpc(_ server: MCPServer, _ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        let request = ["jsonrpc": "2.0", "id": 1, "method": method, "params": params] as [String: Any]
        let line = try #require(String(bytes: try JSONSerialization.data(withJSONObject: request), encoding: .utf8))
        let response = try #require(server.handle(line))
        return try #require(try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
    }

    private func text(_ response: [String: Any]) throws -> (String, Bool) {
        let result = try #require(response["result"] as? [String: Any])
        let content = try #require((result["content"] as? [[String: Any]])?.first)
        return (try #require(content["text"] as? String), result["isError"] as? Bool ?? false)
    }

    private func call(_ server: MCPServer, _ tool: String, _ arguments: [String: Any] = [:]) throws -> (String, Bool) {
        try text(rpc(server, "tools/call", ["name": tool, "arguments": arguments]))
    }

    @Test("Protocol: initialize, tools/list, unknown method, notification")
    func protocolBasics() throws {
        let server = MCPServer(directory: try directory())
        let initialize = try rpc(server, "initialize", ["protocolVersion": "2025-03-26"])
        #expect((initialize["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-03-26")
        let tools = try #require(
            (try rpc(server, "tools/list")["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(
            tools.compactMap { $0["name"] as? String }
                == [
                    "list_recordings", "get_transcript", "get_notes", "save_notes", "transcribe_file",
                    "get_live_transcript",
                ])
        #expect(((try rpc(server, "nope")["error"]) as? [String: Any])?["code"] as? Int == -32601)
        #expect(server.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(server.handle("not json")?.contains("-32700") == true)
    }

    @Test("list_recordings searches, get_transcript falls back to live and rejects bad ids")
    func recordings() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("meeting_2026-09-22_10-00-00_Point hebdo.m4a")
        let b = dir.appendingPathComponent("meeting_2026-09-23_10-00-00.m4a")
        for url in [a, b] { try Data().write(to: url) }
        try "Bonjour budget".write(to: RecordingFiles(audio: a).transcriptText, atomically: true, encoding: .utf8)
        try "Salut".write(to: RecordingFiles(audio: b).liveTranscript, atomically: true, encoding: .utf8)
        let server = MCPServer(directory: dir)

        let (list, _) = try call(server, "list_recordings", ["query": "budget"])
        #expect(list.contains(a.lastPathComponent) && !list.contains(b.lastPathComponent))
        #expect(try call(server, "get_transcript", ["id": a.lastPathComponent]).0 == "Bonjour budget")
        #expect(try call(server, "get_transcript", ["id": b.lastPathComponent]).0.hasSuffix("Salut"))
        for id in ["../x.m4a", "/etc/passwd", "meeting_x.partial.m4a", "meeting_missing.m4a"] {
            #expect(try call(server, "get_transcript", ["id": id]).1)
        }
    }

    @Test("save_notes writes only the notes sidecar (size-capped), get_notes reads it, bad ids rejected")
    func notes() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let trashed = try directory()
        defer { try? FileManager.default.removeItem(at: trashed) }
        let audio = dir.appendingPathComponent("meeting_2026-09-22_10-00-00_Sync.m4a")
        try Data().write(to: audio)
        let server = MCPServer(directory: dir, trash: Self.moving(to: trashed))
        let id = audio.lastPathComponent

        #expect(try call(server, "get_notes", ["id": id]) == ("No notes for this recording yet.", false))
        let markdown = "## Actions\n- [ ] Alice: send the draft\n- [x] Bob: done"
        #expect(
            try call(server, "save_notes", ["id": id, "markdown": markdown]) == ("Notes saved (1 open action).", false))
        #expect(try call(server, "get_notes", ["id": id]) == (markdown, false))
        #expect(
            Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)) == [
                id, "meeting_2026-09-22_10-00-00_Sync.notes.md",
            ])

        #expect(try call(server, "save_notes", ["id": id, "markdown": " "]).1)
        #expect(try call(server, "save_notes", ["id": id]).1)
        #expect(try call(server, "save_notes", ["id": id, "markdown": String(repeating: "a", count: 200_001)]).1)
        #expect(try call(server, "get_notes", ["id": id]).0 == markdown)

        // Same notes again: nothing to keep. Different notes: the old ones go to the Trash first.
        _ = try call(server, "save_notes", ["id": id, "markdown": markdown])
        #expect(try FileManager.default.contentsOfDirectory(atPath: trashed.path).isEmpty)
        _ = try call(server, "save_notes", ["id": id, "markdown": "## Summary\n- new"])
        let old = trashed.appendingPathComponent("meeting_2026-09-22_10-00-00_Sync.notes.md")
        #expect(try String(contentsOf: old, encoding: .utf8) == markdown)
        #expect(try call(server, "get_notes", ["id": id]).0 == "## Summary\n- new")
        let rejected = [
            "../x.m4a", "/tmp/meeting_x.m4a", "meeting_x.partial.m4a", "meeting_missing.m4a", "meeting_x.notes.md",
        ]
        for name in rejected {
            #expect(try call(server, "save_notes", ["id": name, "markdown": "x"]).1)
            #expect(try call(server, "get_notes", ["id": name]).1)
        }
    }

    @Test("save_notes replaces a symlinked notes file instead of writing through it")
    func notesSymlink() throws {
        let dir = try directory()
        let outside = try directory()
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: outside)
        }
        let audio = dir.appendingPathComponent("meeting_2026-09-22_10-00-00.m4a")
        try Data().write(to: audio)
        let trashed = try directory()
        defer { try? FileManager.default.removeItem(at: trashed) }
        let target = outside.appendingPathComponent("secret.txt")
        try "untouched".write(to: target, atomically: true, encoding: .utf8)
        let notes = RecordingFiles(audio: audio).notes
        try FileManager.default.createSymbolicLink(at: notes, withDestinationURL: target)

        #expect(
            !(try call(
                MCPServer(directory: dir, trash: Self.moving(to: trashed)), "save_notes",
                ["id": audio.lastPathComponent, "markdown": "x"]
            ).1))
        #expect(try String(contentsOf: target, encoding: .utf8) == "untouched")
        let type = try FileManager.default.attributesOfItem(atPath: notes.path)[.type] as? FileAttributeType
        #expect(type == .typeRegular)
    }

    @Test("Arguments of the wrong type are errors, not defaults")
    func argumentTypes() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MCPServer(directory: dir)
        for arguments: [String: Any] in [
            ["limit": "5"], ["limit": true], ["limit": 2.5], ["has_notes": "yes"], ["has_notes": 1], ["query": 3],
            ["since": 20_261_201],
        ] {
            #expect(try call(server, "list_recordings", arguments).1)
        }
        #expect(try call(server, "get_notes", ["id": 42]).0 == "`id` must be a string")
        #expect(
            try call(server, "save_notes", ["id": "meeting_x.m4a", "markdown": ["a"]]).0
                == "`markdown` must be a string")
        #expect(!(try call(server, "list_recordings", ["limit": 5, "has_notes": false, "client": NSNull()]).1))
    }

    @Test("ISO dates: a bare day is local and inclusive, a date-time keeps its offset")
    func isoDates() throws {
        let day = try #require(try MCPServer.date("2026-11-10"))
        #expect(day == Calendar.current.startOfDay(for: day))
        let end = try #require(try MCPServer.date("2026-11-10", endOfDay: true))
        #expect(end.timeIntervalSince(day) >= 23 * 3600)
        #expect(try MCPServer.date("2026-11-10T12:00:00+01:00") == Date(timeIntervalSince1970: 1_794_308_400))
        #expect(try MCPServer.date("2026-11-10T11:00:00Z") == Date(timeIntervalSince1970: 1_794_308_400))
        #expect(throws: MCPServer.Failure.self) { try MCPServer.date("10/11/2026") }
        #expect(try MCPServer.date(nil) == nil)
    }

    @Test("list_recordings filters by client, dates, notes, transcription; shows client, series and notes")
    func listFilters() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let names = [
            "meeting_2026-11-03_10-00-00_Sync.m4a", "meeting_2026-11-10_10-00-00_Sync.m4a",
            "meeting_2026-12-01_09-00-00_Solo.m4a",
        ]
        let urls = names.map { dir.appendingPathComponent($0) }
        for url in urls { try Data().write(to: url) }
        let ann = CalendarFixtures.person("Ann", email: "ann@acme.com")
        for url in urls.prefix(2) {
            let start = try #require(CalendarMatcher.recordingDate(fromFilename: url.lastPathComponent))
            let event = CalendarFixtures.event(
                "S@\(url.lastPathComponent)", start, start + 3600, title: "Sync", attendees: [ann])
            try MeetingMetadata(recordingStartedAt: start, event: event).write(nextTo: url)
        }
        try LibraryNotes.write("- [ ] x", for: urls[1])
        try "Hello".write(to: RecordingFiles(audio: urls[0]).transcriptText, atomically: true, encoding: .utf8)
        let server = MCPServer(directory: dir)
        let ids = { (arguments: [String: Any]) throws -> [String] in
            let (text, _) = try call(server, "list_recordings", arguments)
            return names.filter { text.contains($0) }
        }

        let (all, _) = try call(server, "list_recordings")
        #expect(all.contains("client: acme.com") && all.contains("series: Sync") && all.contains("notes: yes"))
        #expect(try ids(["client": "ACME.com"]) == Array(names.prefix(2)))
        #expect(try ids(["since": "2026-11-10"]) == Array(names.suffix(2)))
        #expect(try ids(["until": "2026-11-10"]) == Array(names.prefix(2)))
        #expect(try ids(["has_notes": true]) == [names[1]])
        #expect(try ids(["has_notes": false, "untranscribed": true]) == [names[2]])
        #expect(try call(server, "list_recordings", ["since": "last week"]).1)
    }

    @Test("transcribe_file rejects bad paths and returns an existing transcript without uploading")
    func transcribeFile() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MCPServer(directory: dir)
        let audio = dir.appendingPathComponent("interview.mp4")
        try Data().write(to: audio)
        let files = RecordingFiles(audio: audio)
        try "Bonjour".write(to: files.transcriptText, atomically: true, encoding: .utf8)

        for path in [
            "", "interview.mp4", dir.path, dir.appendingPathComponent("missing.mp4").path, files.transcriptText.path,
        ] {
            #expect(try call(server, "transcribe_file", ["path": path]).1)
        }
        try Data("{}".utf8).write(to: files.transcriptJSON)
        #expect(try call(server, "transcribe_file", ["path": audio.path, "language": "English"]).1)
        #expect(try call(server, "transcribe_file", ["path": audio.path]) == ("Bonjour", false))
    }

    @Test("get_live_transcript: fresh .partial only")
    func live() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MCPServer(directory: dir)
        #expect(try call(server, "get_live_transcript").0 == "No recording in progress.")

        let audio = dir.appendingPathComponent("meeting_2026-09-23_10-00-00_Daily.m4a")
        let partial = dir.appendingPathComponent("meeting_2026-09-23_10-00-00_Daily.partial.m4a")
        try Data().write(to: partial)
        try "**[00:01] Me** — hello".write(
            to: RecordingFiles(audio: audio).liveTranscript, atomically: true, encoding: .utf8)
        let (fresh, _) = try call(server, "get_live_transcript")
        #expect(fresh.contains("Daily") && fresh.contains("hello"))

        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -600)], ofItemAtPath: partial.path)
        #expect(try call(server, "get_live_transcript").0 == "No recording in progress.")
    }
}

@Suite("MCPInstall")
struct MCPInstallTests {
    @Test("Claude Code command quotes paths the shell would split")
    func command() {
        #expect(
            MCPInstall.claudeCodeCommand(executable: "/Applications/Meety.app/Contents/MacOS/MeetingRecorder")
                == "claude mcp add meety -- /Applications/Meety.app/Contents/MacOS/MeetingRecorder mcp")
        #expect(
            MCPInstall.claudeCodeCommand(executable: "/Users/a b/it's/MeetingRecorder")
                == "claude mcp add meety -- '/Users/a b/it'\\''s/MeetingRecorder' mcp")
    }

    @Test("Client config is valid JSON naming the executable and the mcp argument")
    func json() throws {
        let json = MCPInstall.clientConfigJSON(executable: "/A B/MeetingRecorder")
        let root = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let server = try #require((root["mcpServers"] as? [String: Any])?["meety"] as? [String: Any])
        #expect(server["command"] as? String == "/A B/MeetingRecorder")
        #expect(server["args"] as? [String] == ["mcp"])
        let command = try #require(json.range(of: "\"command\""))
        let args = try #require(json.range(of: "\"args\""))
        #expect(command.lowerBound < args.lowerBound)
        #expect(MCPInstall.clientConfigJSON(executable: "/a\"b").contains(#""command": "/a\"b""#))
    }
}
