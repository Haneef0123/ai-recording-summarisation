import Foundation

extension Line {
    var formatted: String { "[\(Notes.ist(start, "HH:mm:ss"))] \(speaker.rawValue): \(text)" }
}

enum Notes {
    static func ist(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Kolkata")
        f.dateFormat = format
        return f.string(from: date)
    }

    static func transcript(_ lines: [Line]) -> String { lines.map(\.formatted).joined(separator: "\n") }

    static func markdown(start: Date, end: Date, summary: String, explanations: [Explanation],
                         lines: [Line]) -> String {
        let secs = Int(end.timeIntervalSince(start))
        let asked = explanations.map { e in
            "### \(ist(e.time, "HH:mm:ss"))\(e.question.isEmpty ? "" : " - \(e.question)")\n\n\(e.answer)"
        }
        return """
            # Huddle \(ist(start, "yyyy-MM-dd HH:mm")) IST

            Duration: \(secs / 60) min \(secs % 60) s

            \(summary)

            ## Explanations during the call

            \(asked.isEmpty ? "None." : asked.joined(separator: "\n\n"))

            ## Transcript

            \(transcript(lines))

            """
    }

    /// Writes ~/Documents/huddle-notes/YYYY-MM-DD HHmmss.md (IST start time); never any audio.
    static func write(_ markdown: String, start: Date) throws -> URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/huddle-notes")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(ist(start, "yyyy-MM-dd HHmmss")).md")
        try markdown.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
