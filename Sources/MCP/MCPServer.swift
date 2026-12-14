import Foundation

/// Minimal MCP server over stdio (one JSON-RPC message per line) that exposes the recordings
/// folder to an LLM: past transcripts and the live transcript of the recording in progress.
/// Works on files, so it works while the app is closed. Every tool reads except two that write: `save_notes` (`<rec>.notes.md`
/// only) and `transcribe_file` (`.txt` + `.transcript.json` next to the file, see `MCPTranscriber`). Nothing but JSON-RPC may reach stdout.
/// ponytail: the live text is the `.live.md` finals (10–30 s behind); volatile text would need
/// the app process (HTTP) — upgrade then.
struct MCPServer: Sendable {
    let directory: URL?
    /// A `.partial` file untouched for longer than this is a crashed recording, not a live one
    /// (the writer fragments every 10 s).
    static let liveFreshness: TimeInterval = 60
    /// Where `save_notes` puts the notes it replaces; injected by tests (no real Trash).
    let trash: @Sendable (URL) throws -> Void

    init(
        directory: URL? = try? FileSystemUtilities.recordingsDirectory(),
        trash: @escaping @Sendable (URL) throws -> Void = {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    ) {
        self.directory = directory
        self.trash = trash
    }

    func run() {
        while let line = readLine() {
            guard let response = handle(line) else { continue }
            FileHandle.standardOutput.write(Data((response + "\n").utf8))
        }
    }

    // MARK: JSON-RPC

    /// Response line for one request line; `nil` for notifications.
    func handle(_ line: String) -> String? {
        guard let data = line.data(using: .utf8),
            let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return Self.encode(["jsonrpc": "2.0", "id": NSNull(), "error": Self.error(-32700, "Parse error")]) }
        guard let id = message["id"] else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        var response: [String: Any] = ["jsonrpc": "2.0", "id": id]
        switch message["method"] as? String {
        case "initialize":
            response["result"] = [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": [
                    "name": "meety",
                    "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev",
                ],
            ]
        case "ping":
            response["result"] = [String: Any]()
        case "tools/list":
            response["result"] = ["tools": Self.tools]
        case "tools/call":
            guard let name = params["name"] as? String, Self.tools.contains(where: { $0["name"] as? String == name })
            else {
                response["error"] = Self.error(-32602, "Unknown tool")
                break
            }
            let (text, isError) = call(name, arguments: params["arguments"] as? [String: Any] ?? [:])
            response["result"] = ["content": [["type": "text", "text": text]], "isError": isError]
        default:
            response["error"] = Self.error(-32601, "Method not found")
        }
        return Self.encode(response)
    }

    private static func error(_ code: Int, _ message: String) -> [String: Any] {
        ["code": code, "message": message]
    }

    private static func encode(_ object: [String: Any]) -> String {
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
    }
}

extension MCPServer {
    // MARK: Tools

    private static var tools: [[String: Any]] {
        [
            [
                "name": "list_recordings",
                "description":
                    "Lists Meety recordings, newest first: id, date, title, participants, client, series (a "
                    + "recurring meeting), which transcripts exist and whether notes exist. Filters combine. To "
                    + "prepare a meeting, list the client's or the series' last recordings and read their notes "
                    + "(get_notes) before their transcripts.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "query": [
                            "type": "string",
                            "description":
                                "Every word must appear in the title, participants, transcript or notes",
                        ],
                        "client": [
                            "type": "string", "description": "Client name or email domain, as list_recordings shows it",
                        ],
                        "since": ["type": "string", "description": "ISO date (2026-12-01), inclusive"],
                        "until": ["type": "string", "description": "ISO date, inclusive"],
                        "has_notes": [
                            "type": "boolean", "description": "Only recordings with (true) or without notes",
                        ],
                        "untranscribed": [
                            "type": "boolean", "description": "Only recordings without a final transcript",
                        ],
                        "limit": ["type": "integer", "description": "Default 20"],
                    ],
                ],
            ],
            [
                "name": "get_transcript",
                "description":
                    "Full transcript of a recording (falls back to the live transcript when there is no final one).",
                "inputSchema": [
                    "type": "object",
                    "properties": ["id": ["type": "string", "description": "`id` from list_recordings"]],
                    "required": ["id"],
                ],
            ],
            [
                "name": "get_notes",
                "description":
                    "Meeting notes of a recording (Markdown), written earlier with save_notes or by the user.",
                "inputSchema": [
                    "type": "object",
                    "properties": ["id": ["type": "string", "description": "`id` from list_recordings"]],
                    "required": ["id"],
                ],
            ],
            [
                "name": "save_notes",
                "description":
                    "Saves the meeting notes of a recording, shown first in Meety's Library. Replaces the whole "
                    + "notes: call get_notes first and keep what the user wrote. Write them in the transcript's "
                    + "language, from the transcript only (no invented facts), short: `## Summary` (3-5 bullets), "
                    + "`## Decisions`, `## Actions` as checkboxes `- [ ] Who: what (due date)` (`- [x]` when "
                    + "done; Meety lists the open ones and lets the user tick them), then `## Open questions` if any. "
                    + "Max 200 KB. Different notes already there are moved to the macOS Trash first.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "`id` from list_recordings"],
                        "markdown": ["type": "string", "description": "The whole notes, in Markdown"],
                    ],
                    "required": ["id", "markdown"],
                ],
            ],
            [
                "name": "transcribe_file",
                "description":
                    "Transcribes any local audio or video file with the WhisperX server set in Meety (speakers "
                    + "included). Takes minutes: waits for the result, saves `.txt` + `.transcript.json` next to "
                    + "the file and returns the text. Calling it again on a transcribed file returns the saved text.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Absolute path (`~` allowed)"],
                        "vocabulary": [
                            "type": "string",
                            "description":
                                "Optional comma-separated words Whisper should expect, picked from the context: "
                                + "people and company names, product names, acronyms, jargon. Most important "
                                + "first, ~300 characters max (Whisper only reads the start). Added to the glossary "
                                + "set in Meety.",
                        ],
                        "speakers": [
                            "type": "integer",
                            "description":
                                "Optional exact number of people who speak in the file, when known (e.g. 4 for "
                                + "3 players and a game master). Without it, Meety's setting is an upper bound "
                                + "(2 by default), so more voices get merged.",
                        ],
                        "language": [
                            "type": "string",
                            "description":
                                "Optional ISO 639-1 code of the language spoken (`en`, `fr`, `es`, `de`…). Give it "
                                + "whenever you know it: Whisper forced to a wrong language translates the speech. "
                                + "Without it: the language Meety kept for its recording, else Meety's setting.",
                        ],
                    ],
                    "required": ["path"],
                ],
            ],
            [
                "name": "get_live_transcript",
                "description":
                    "Live transcript of the meeting being recorded right now (a few seconds to 30 s behind).",
                "inputSchema": ["type": "object", "properties": [String: Any]()],
            ],
        ]
    }

    private func call(_ name: String, arguments: [String: Any]) -> (String, Bool) {
        do {
            return (try result(of: name, arguments: Arguments(values: arguments)), false)
        } catch {
            return (error.text, true)
        }
    }

    /// A tool error shown to the LLM as is.
    struct Failure: Error {
        let text: String
    }

    /// Typed access to the LLM's arguments: a value of the wrong type is an error, not a silent default.
    struct Arguments {
        let values: [String: Any]

        private func value<T>(_ key: String, _ type: String) throws(Failure) -> T? {
            guard let raw = values[key], !(raw is NSNull) else { return nil }
            // JSON booleans and numbers both bridge to Bool and Int: tell them apart before casting.
            let isBool = CFGetTypeID(raw as CFTypeRef) == CFBooleanGetTypeID()
            guard isBool == (T.self == Bool.self), let typed = raw as? T else {
                throw Failure(text: "`\(key)` must be \(type)")
            }
            return typed
        }

        func string(_ key: String) throws(Failure) -> String? { try value(key, "a string") }
        func int(_ key: String) throws(Failure) -> Int? { try value(key, "an integer") }
        // Absent, true and false are three different filters.
        // swiftlint:disable:next discouraged_optional_boolean
        func bool(_ key: String) throws(Failure) -> Bool? { try value(key, "a boolean") }
    }

    private func result(of name: String, arguments: Arguments) throws(Failure) -> String {
        if name == "transcribe_file" {
            let (text, isError) = MCPTranscriber.transcribe(
                path: try arguments.string("path") ?? "", vocabulary: try arguments.string("vocabulary") ?? "",
                speakers: try arguments.int("speakers"), language: try arguments.string("language"))
            if isError { throw Failure(text: text) }
            return text
        }
        guard let directory else { throw Failure(text: "Recordings folder unavailable") }
        switch name {
        case "list_recordings":
            return try listRecordings(in: directory, arguments: arguments)
        case "get_transcript":
            return try transcript(of: recording(arguments.string("id"), in: directory))
        case "get_notes":
            return LibraryNotes.read(for: try recording(arguments.string("id"), in: directory))
                ?? "No notes for this recording yet."
        case "save_notes":
            return try saveNotes(arguments.string("markdown"), for: recording(arguments.string("id"), in: directory))
        default:
            return liveTranscript(in: directory)
        }
    }

    /// Trust boundary: the id comes from the LLM, so it must be a plain recording filename.
    private func recording(_ id: String?, in directory: URL) throws(Failure) -> URL {
        guard let id, id == URL(fileURLWithPath: id).lastPathComponent,
            id.hasPrefix(Constants.Permissions.recordingPrefix + "_"),
            !id.hasSuffix(".partial.m4a")
        else { throw Failure(text: "Invalid id") }
        let audio = directory.appendingPathComponent(id)
        guard audio.pathExtension == Constants.Permissions.recordingExtension,
            FileManager.default.fileExists(atPath: audio.path)
        else { throw Failure(text: "Recording not found") }
        return audio
    }

    /// Writes `<rec>.notes.md` only, nothing else of the recording; different notes already there go
    /// to the Trash first (an LLM that skipped get_notes can't wipe what the user wrote).
    private func saveNotes(_ markdown: String?, for audio: URL) throws(Failure) -> String {
        guard let markdown, !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure(text: "`markdown` is empty")
        }
        guard markdown.utf8.count <= LibraryNotes.maxSize else {
            throw Failure(text: "Notes too long (max \(LibraryNotes.maxSize / 1000) KB)")
        }
        do {
            let existing = RecordingFiles(audio: audio).notes
            if let old = LibraryNotes.read(for: audio), old != markdown { try trash(existing) }
            try LibraryNotes.write(markdown, for: audio)
        } catch {
            throw Failure(text: "Notes not saved: \(error.localizedDescription)")
        }
        let open = LibraryNotes.tasks(in: markdown).filter { !$0.done }.count
        return "Notes saved (\(open) open action\(open == 1 ? "" : "s"))."
    }

    /// `2026-12-01` (local day) or a full ISO 8601 date-time; `endOfDay` moves a bare day to its end.
    static func date(_ text: String?, endOfDay: Bool = false) throws(Failure) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        guard let start = try? Date(text, strategy: day) else {
            throw Failure(text: "`since` / `until` must be ISO dates (2026-12-01)")
        }
        return endOfDay ? Calendar.current.date(byAdding: .day, value: 1, to: start) : start
    }

    private func listRecordings(in directory: URL, arguments: Arguments) throws(Failure) -> String {
        let since = try Self.date(arguments.string("since"))
        let until = try Self.date(arguments.string("until"), endOfDay: true)
        let client = try arguments.string("client").map(RecordingLibrary.fold)
        let hasNotes = try arguments.bool("has_notes")
        let untranscribed = try arguments.bool("untranscribed")
        let query = try arguments.string("query") ?? ""
        let limit = try arguments.int("limit") ?? 20
        let entries = RecordingLibrary.load(CalendarMonitor.recordingsOnDisk(in: directory), withDuration: false)
        let domain = RecordingLibrary.userDomain(entries)
        let series = Dictionary(RecordingLibrary.series(entries).map { ($0.key, $0.title) }) { first, _ in first }
        let kept = entries.filter { entry in
            if let client, !client.isEmpty,
                RecordingLibrary.client(of: entry, userDomain: domain).map(RecordingLibrary.fold) != client
            {
                return false
            }
            if let since, (entry.date ?? .distantPast) < since { return false }
            if let until, (entry.date ?? .distantFuture) >= until { return false }
            if let hasNotes, (entry.notes != nil) != hasNotes { return false }
            if let untranscribed, (entry.transcript == nil) != untranscribed { return false }
            return true
        }
        let hits = RecordingLibrary.search(kept, query: query).prefix(max(limit, 1))
        let lines = hits.map { hit -> String in
            let entry = hit.entry
            let date = entry.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "?"
            var line = "- id: \(entry.audio.lastPathComponent) | \(date) | \(entry.title ?? "(untitled)")"
            if !entry.participants.isEmpty { line += " | with " + entry.participants.joined(separator: ", ") }
            if let client = RecordingLibrary.client(of: entry, userDomain: domain) { line += " | client: \(client)" }
            if let title = RecordingLibrary.seriesKey(of: entry).flatMap({ series[$0] }) {
                line += " | series: \(title)"
            }
            line +=
                " | transcript: \(entry.transcript == nil ? "no" : "yes"), live: \(entry.live == nil ? "no" : "yes")"
                + ", notes: \(entry.notes == nil ? "no" : "yes")"
            if let snippet = hit.snippet { line += "\n  " + snippet }
            return line
        }
        return lines.isEmpty ? "No recording found." : lines.joined(separator: "\n")
    }

    private func transcript(of audio: URL) throws(Failure) -> String {
        let files = RecordingFiles(audio: audio)
        let final = try? String(contentsOf: files.transcriptText, encoding: .utf8)
        guard let text = final ?? (try? String(contentsOf: files.liveTranscript, encoding: .utf8)) else {
            throw Failure(text: "No transcript for this recording.")
        }
        return (final == nil ? "(live transcript, no final one yet)\n\n" : "") + text
    }

    private func liveTranscript(in directory: URL) -> String {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let partials =
            ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? [])
            .filter { $0.lastPathComponent.hasSuffix(".partial.m4a") }
            .compactMap { url -> (URL, Date)? in
                guard let modified = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate,
                    -modified.timeIntervalSinceNow < Self.liveFreshness
                else { return nil }
                return (url, modified)
            }
        guard let current = partials.max(by: { $0.1 < $1.1 })?.0 else { return "No recording in progress." }
        let name = current.lastPathComponent.replacingOccurrences(of: ".partial.m4a", with: ".m4a")
        let audio = directory.appendingPathComponent(name)
        let title = RecordingLibrary.titleFromFilename(name).map { " — \($0)" } ?? ""
        let text = (try? String(contentsOf: RecordingFiles(audio: audio).liveTranscript, encoding: .utf8)) ?? ""
        return "Recording in progress\(title) (\(name))\n\n" + (text.isEmpty ? "(nothing transcribed yet)" : text)
    }
}
