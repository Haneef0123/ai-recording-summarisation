import Foundation

/// One question and its answer, as one card in the history.
struct AnswerCard: Identifiable, Equatable {
    let id = UUID()
    let time: Date
    let question: String
    var text = ""
    var loading = true
    var seconds: Double?  // how long the answer took

    var parts: AnswerParts { AnswerParts.parse(text) }
}

/// An answer split into the bullets to glance at and the script to read out.
struct AnswerParts: Equatable {
    var keyPoints: [String] = []
    var script: [String] = []  // one sentence each
    var code: String?  // a coding question gets a full solution here, in place of the key points

    /// Rough time to say the script at 150 words a minute, rounded to 5 seconds.
    var speakSeconds: Int {
        let words = script.joined(separator: " ").split(separator: " ").count
        return max(5, Int((Double(words) / 150 * 60 / 5).rounded()) * 5)
    }

    /// Reads "**Key points**" bullets and the "**Say it**" paragraph. Without a "Say it" part (Repo mode),
    /// every line is a point and there is no script.
    static func parse(_ answer: String) -> AnswerParts {
        var parts = AnswerParts()
        var scriptText: [String] = []
        var inScript = false
        var text = answer
        // a fenced code block (with its "**Code**" label) comes out first, so its symbols and backticks stay as written
        let fence = "(\\*\\*Code\\*\\*[^\\n]*\\n\\s*)?```[A-Za-z]*\\n[\\s\\S]*?\\n```"
        if let range = text.range(of: fence, options: .regularExpression) {
            parts.code = String(text[range])
                .replacingOccurrences(of: "^(\\*\\*Code\\*\\*[^\\n]*\\n\\s*)?```[A-Za-z]*\\n", with: "", options: .regularExpression)
                .replacingOccurrences(of: "\\n```$", with: "", options: .regularExpression)
            text.removeSubrange(range)
        }
        let plain = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        for raw in plain.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let lower = line.lowercased()
            if lower.hasPrefix("say it") {
                inScript = true
                let rest = line.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: ": ").union(.whitespaces))
                if !rest.isEmpty { scriptText.append(rest) }
            } else if lower.hasPrefix("key points") {
                continue
            } else if inScript {
                scriptText.append(line)
            } else {
                parts.keyPoints.append(line.replacingOccurrences(
                    of: "^([-•*]|\\d+[.)])\\s*", with: "", options: .regularExpression))
            }
        }
        let joined = scriptText.joined(separator: " ")
        joined.enumerateSubstrings(in: joined.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let s = sentence?.trimmingCharacters(in: .whitespaces), !s.isEmpty { parts.script.append(s) }
        }
        return parts
    }
}
