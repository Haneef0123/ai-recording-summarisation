import Foundation

/// The reply to "a requirement was added": what to change in the steps already typed, and the steps still to do.
struct Rework: Equatable {
    var edits: [String] = []
    var steps: [TaskStep] = []
    var say = ""

    static func parse(_ text: String) -> Rework {
        var r = Rework()
        for (title, lines) in TaskPlan.sections(text) {
            let items = lines.map(TaskPlan.clean).filter { !$0.isEmpty }
            switch title {
            case "changes to finished steps": r.edits = items.filter { $0.lowercased() != "none" }
            case "steps":
                r.steps = items.compactMap { s in
                    let p = s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "`"))) }
                    return p[0].isEmpty ? nil : TaskStep(title: p[0], path: p.count > 1 ? p[1] : "", place: p.count > 2 ? p[2] : "")
                }
            case "say": r.say = items.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{201D}"))
            default: break
            }
        }
        return r
    }
}

extension TaskPlan {
    /// Keeps the first `from` steps as typed and replaces the rest. The code of the new steps and the closing
    /// checks are written again; `rawPlan` gets a note, so a fresh process that carries on knows what changed.
    mutating func applyRework(_ r: Rework, from: Int, requirements: [String]) {
        steps = Array(steps.prefix(from)) + r.steps
        check = []
        talkTrack = []
        var note = "\n\nRequirements added later: " + requirements.joined(separator: "; ")
        if !r.edits.isEmpty { note += "\nChanges to steps 1 to \(from): " + r.edits.joined(separator: " ") }
        note += "\nThe steps from \(from + 1) on were reworked to:\n" + r.steps.enumerated().map {
            "\(from + $0.offset + 1). \($0.element.title) | \($0.element.path) | \($0.element.place)"
        }.joined(separator: "\n")
        rawPlan += note
    }
}
