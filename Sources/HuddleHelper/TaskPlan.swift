import Foundation

struct TaskFile: Equatable { var path: String; var kind: String; var purpose: String }

struct TaskStep: Equatable {
    var title: String
    var path = ""
    var place = ""  // where in the file, in a few words
    var code = ""
    var say = ""
}

/// What the task lane returns, read from markdown headings so a missing or odd section only leaves that part empty.
struct TaskPlan: Equatable {
    var understood: [String] = []
    var unclear: [String] = []
    var questions: [String] = []
    var approach: [String] = []
    var files: [TaskFile] = []
    var steps: [TaskStep] = []
    var sayFirst: [String] = []
    var check: [String] = []
    var talkTrack: [String] = []
    var rawPlan = ""
    var rawSolution = ""

    var hasSolution: Bool { steps.contains { !$0.code.isEmpty } }

    // MARK: Reading

    /// Stage 1: the sections `## Understood` to `## Say first`.
    static func parse(_ text: String) -> TaskPlan {
        var plan = TaskPlan()
        plan.rawPlan = text
        for (title, lines) in sections(text) {
            let items = lines.map(clean).filter { !$0.isEmpty }
            switch title {
            case "understood": plan.understood = items
            case "unclear": plan.unclear = items.filter { $0.lowercased() != "none" }
            case "ask the interviewer": plan.questions = items
            case "approach": plan.approach = items
            case "files": plan.files = items.map { f in
                let p = f.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "`"))) }
                return TaskFile(path: p[0], kind: p.count > 1 ? p[1] : "", purpose: p.count > 2 ? p[2] : "")
            }
            case "steps": plan.steps = items.map { s in
                let p = s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "`"))) }
                return TaskStep(title: p[0], path: p.count > 1 ? p[1] : "", place: p.count > 2 ? p[2] : "")
            }
            case "say first": plan.sayFirst = sentences(items.joined(separator: " "))
            default: break
            }
        }
        return plan
    }

    /// Stage 2: `### N. title` blocks (path, a fenced code block, a Say line), then `## Check` and `## Talk track`.
    mutating func applySolution(_ text: String) {
        rawSolution = text
        var current = -1
        var inFence = false
        var code: [String] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if inFence, current >= 0 { steps[current].code = code.joined(separator: "\n"); code = [] }
                inFence.toggle()
            } else if inFence {
                code.append(raw)
            } else if line.hasPrefix("### ") {
                let heading = String(line.dropFirst(4)).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
                let number = Int(heading.prefix { $0.isNumber })  // read before the number is taken off the title
                let title = heading.replacingOccurrences(of: "^\\d+[.)]?\\s*", with: "", options: .regularExpression)
                if let n = number, n >= 1, n <= steps.count { current = n - 1 }
                else { steps.append(TaskStep(title: title)); current = steps.count - 1 }
            } else if current >= 0, line.lowercased().hasPrefix("path:") {
                steps[current].path = line.dropFirst(5).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "`")))
            } else if current >= 0, line.lowercased().hasPrefix("say:") {
                steps[current].say = TaskPlan.clean(String(line.dropFirst(4)))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{201D}"))
            }
        }
        for (title, lines) in TaskPlan.sections(text) {
            let items = lines.map(TaskPlan.clean).filter { !$0.isEmpty }
            if title == "check" { check = items }
            if title == "talk track" { talkTrack = TaskPlan.sentences(items.joined(separator: " ")) }
        }
    }

    // MARK: Showing it in the usual card shape

    /// Key points are the build steps (and the first doubt), the script is what to say first.
    var planCardText: String {
        guard !steps.isEmpty || !sayFirst.isEmpty else { return rawPlan }
        var points = steps.prefix(7).map { s in "- " + s.title + (s.path.isEmpty ? "" : " (\(s.path))") }
        if steps.count > 7 { points.append("- and \(steps.count - 7) more step" + (steps.count == 8 ? "" : "s")) }
        if let doubt = unclear.first { points.append("- Unclear: \(doubt)") }
        let say = sayFirst.isEmpty ? questions.joined(separator: " ") : sayFirst.joined(separator: " ")
        return "**Key points**\n" + points.joined(separator: "\n") + "\n**Say it**\n" + say
    }

    /// All the step code in one block, each part headed by its file, and the talk track as the script.
    var solutionCardText: String {
        guard hasSolution else { return rawSolution }
        let blocks = steps.enumerated().filter { !$0.element.code.isEmpty }.map { i, s in
            "// \(i + 1). \(s.title)" + (s.path.isEmpty ? "" : " · \(s.path)") + "\n" + s.code
        }
        let say = talkTrack.isEmpty ? steps.map(\.say).filter { !$0.isEmpty }.joined(separator: " ") : talkTrack.joined(separator: " ")
        return "**Code**\n```javascript\n" + blocks.joined(separator: "\n\n") + "\n```\n**Say it**\n" + say
    }

    // MARK: Helpers

    /// The reply for the saved notes: its headings go down two levels so they sit inside the note's own sections.
    /// Lines inside code fences stay as they are.
    static func forNotes(_ text: String) -> String {
        var inFence = false
        return text.components(separatedBy: "\n").map { line in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); return line }
            guard !inFence else { return line }
            if line.hasPrefix("### ") { return "##### " + line.dropFirst(4) }
            if line.hasPrefix("## ") { return "#### " + line.dropFirst(3) }
            return line
        }.joined(separator: "\n")
    }

    /// `## Heading` sections, lowercased, ignoring headings inside code fences.
    static func sections(_ text: String) -> [(String, [String])] {
        var result: [(String, [String])] = []
        var inFence = false
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inFence.toggle() }
            if !inFence, line.hasPrefix("## ") {
                result.append((clean(String(line.dropFirst(3))).lowercased(), []))
            } else if !result.isEmpty {
                result[result.count - 1].1.append(raw)
            }
        }
        return result
    }

    /// A line without its bullet or number, bold marks and backticks.
    static func clean(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "^([-•*]|\\d+[.)])\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in
            // the model often wraps what to say in quotation marks
            if let s = s?.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\"\u{201C}\u{201D}"))), !s.isEmpty { out.append(s) }
        }
        return out
    }
}
