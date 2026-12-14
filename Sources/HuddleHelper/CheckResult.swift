import Foundation

/// What a look at the candidate's editor found, read from the sections of the reply.
struct CheckResult: Equatable {
    var file = ""  // the file in the tab, or empty when it could not be told
    var step = 0  // the step it was compared with, from 0
    var done: [String] = []
    var differs: [String] = []  // different from the plan but works the same
    var missing: [String] = []
    var fix = ""  // a small patch for the most important problem
    var met: [Int] = []  // numbers of the requirements the visible code already meets
    var ahead: Int?  // the last step number (from 1) whose work is already in the code
    var time = Date()

    init(step: Int = 0, time: Date = Date()) { self.step = step; self.time = time }

    static func parse(_ text: String, step: Int) -> CheckResult {
        var r = CheckResult()
        r.step = step
        func list(_ lines: [String]) -> [String] {
            lines.map(TaskPlan.clean).filter { !$0.isEmpty && $0.lowercased() != "none" }
        }
        for (title, lines) in TaskPlan.sections(text) {
            switch title {
            case "file":
                let name = list(lines).first ?? ""
                r.file = name.lowercased() == "unknown" ? "" : name.trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            case "done": r.done = list(lines)
            case "differs": r.differs = list(lines)
            case "missing": r.missing = list(lines)
            case "fix": r.fix = code(in: lines)
            case "requirements met": r.met = numbers(in: lines.joined(separator: " "))
            case "ahead": r.ahead = numbers(in: lines.joined(separator: " ")).first
            default: break
            }
        }
        return r
    }

    /// The fenced block of a section, or nothing when the section only says "none".
    private static func code(in lines: [String]) -> String {
        var out: [String] = []
        var inFence = false
        for raw in lines {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle(); continue }
            if inFence { out.append(raw) }
        }
        return out.joined(separator: "\n")
    }

    private static func numbers(in text: String) -> [Int] {
        text.split { !$0.isNumber }.compactMap { Int($0) }
    }

    /// Nothing is wrong, nothing is missing.
    var isClean: Bool { missing.isEmpty && fix.isEmpty }
}

/// The reply to "Add to task": what a further screen adds.
struct AddedScreen: Equatable {
    var requirements: [String] = []
    var notes: [String] = []
    var isQuestion = false  // copied text that is a question for the candidate, not a change to the task

    static func parse(_ text: String) -> AddedScreen {
        var a = AddedScreen()
        for (title, lines) in TaskPlan.sections(text) {
            let items = lines.map(TaskPlan.clean).filter { !$0.isEmpty && $0.lowercased() != "none" }
            if title == "new requirements" { a.requirements = items }
            if title == "notes" { a.notes = items }
            if title == "kind" { a.isQuestion = items.first?.lowercased().hasPrefix("question") ?? false }
        }
        return a
    }
}

/// A sentence the interviewer said aloud, read for a change to the task.
enum SpokenRequirement {
    /// The requirement in the reply, or nil when it was a question, a hint or small talk.
    static func parse(_ text: String?) -> String? {
        guard let text else { return nil }
        var kind = "", said = ""
        for (title, lines) in TaskPlan.sections(text) {
            let items = lines.map(TaskPlan.clean).filter { !$0.isEmpty }
            if title == "kind" { kind = items.first?.lowercased() ?? "" }
            if title == "new requirement" { said = items.first ?? "" }
        }
        return kind.hasPrefix("requirement") && !said.isEmpty && said.lowercased() != "none" ? said : nil
    }
}
