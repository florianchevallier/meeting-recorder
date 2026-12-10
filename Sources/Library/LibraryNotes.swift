import Foundation

/// One `- [ ]` / `- [x]` item of a recording's notes.
struct NoteTask: Equatable, Sendable, Hashable {
    /// 0-based line in the notes file: what a toggle rewrites.
    let line: Int
    let text: String
    let done: Bool
}

/// Pure reading of `<rec>.notes.md` (written by an MCP client or in the Library): blocks to
/// render line by line, and the action items. No Markdown engine: headings, lists, checkboxes,
/// code blocks and paragraphs cover what an assistant writes; inline styling is `AttributedString(markdown:)`.
enum LibraryNotes {

    enum Block: Equatable, Sendable {
        case heading(level: Int, text: String)
        /// `marker`: "3." for a numbered item, nil for a bullet.
        case bullet(indent: Int, marker: String?, text: String)
        case task(indent: Int, NoteTask)
        /// One line inside a ``` fence (fences themselves are dropped).
        case code(String)
        case paragraph(String)
        case blank
    }

    /// Largest notes file `save_notes` accepts (bytes).
    static let maxSize = 200_000

    static func blocks(_ markdown: String) -> [Block] {
        var inCode = false
        return markdown.components(separatedBy: "\n").enumerated().compactMap { index, raw in
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCode.toggle()
                return nil
            }
            if inCode { return .code(line) }
            // Two spaces or one tab per level.
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
            if let match = line.wholeMatch(of: /\s*[-*+]\s+\[([ xX])\]\s+(.*)/) {
                return .task(indent: indent, NoteTask(line: index, text: String(match.2), done: match.1 != " "))
            }
            if let match = line.wholeMatch(of: /(#{1,6})\s+(.*)/) {
                return .heading(level: match.1.count, text: String(match.2))
            }
            if let match = line.wholeMatch(of: /\s*[-*+]\s+(.*)/) {
                return .bullet(indent: indent, marker: nil, text: String(match.1))
            }
            if let match = line.wholeMatch(of: /\s*(\d+[.)])\s+(.*)/) {
                return .bullet(indent: indent, marker: String(match.1), text: String(match.2))
            }
            let text = line.trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? .blank : .paragraph(text)
        }
    }

    /// Every checkbox item outside code blocks, in file order.
    static func tasks(in markdown: String) -> [NoteTask] {
        blocks(markdown).compactMap {
            if case .task(_, let task) = $0 { task } else { nil }
        }
    }

    /// `markdown` with `task` checked or unchecked; nil when that line no longer holds that task in
    /// that state (the file changed since it was read).
    static func toggling(_ task: NoteTask, in markdown: String) -> String? {
        var lines = markdown.components(separatedBy: "\n")
        guard tasks(in: markdown).contains(task), let box = lines[task.line].firstRange(of: /\[[ xX]\]/) else {
            return nil
        }
        lines[task.line].replaceSubrange(box, with: task.done ? "[ ]" : "[x]")
        return lines.joined(separator: "\n")
    }

    /// True when the file changed on disk since the editor opened on `base` (nil = no file).
    static func changedElsewhere(base: String?, onDisk: String?) -> Bool {
        (base ?? "") != (onDisk ?? "")
    }

    /// The task's text as VoiceOver reads it: inline Markdown dropped.
    static func plainText(_ text: String) -> String {
        let attributed = try? AttributedString(
            markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        return attributed.map { String($0.characters) } ?? text
    }

    // MARK: - Files

    static func read(for audio: URL) -> String? {
        try? String(contentsOf: RecordingFiles(audio: audio).notes, encoding: .utf8)
    }

    /// Atomic write; blank text moves the file to the Trash (no empty sidecar, nothing lost for good).
    static func write(_ markdown: String, for audio: URL) throws {
        let url = RecordingFiles(audio: audio).notes
        if markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        } else {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Re-reads the file, flips `task` and writes it back; false when the task moved meanwhile.
    @discardableResult
    static func toggle(_ task: NoteTask, for audio: URL) throws -> Bool {
        guard let text = read(for: audio), let toggled = toggling(task, in: text) else { return false }
        try write(toggled, for: audio)
        return true
    }
}
