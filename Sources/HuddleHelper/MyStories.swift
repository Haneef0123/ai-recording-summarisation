import Foundation

/// The user's own stories (a bug, a hard task, a mistake), written ahead of time and kept outside this git repo in
/// huddle-notes/stories/stories.md. A story is a `## ` section, and it is used only when it has the line `Status: confirmed`.
enum MyStories {
    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/huddle-notes/stories/stories.md")
    }

    /// The confirmed sections, without any line still marked TO CONFIRM.
    static func confirmed(in file: URL = file) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var sections: [[String]] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") { sections.append([line]) } else if !sections.isEmpty { sections[sections.count - 1].append(line) }
        }
        return sections
            .filter { $0.contains { $0.trimmingCharacters(in: .whitespaces).lowercased() == "status: confirmed" } }
            .map { $0.filter { !$0.contains("TO CONFIRM") }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// The system prompt part with the stories, or nil when none is confirmed.
    static func prompt(in file: URL = file) -> String? {
        let stories = confirmed(in: file)
        guard !stories.isEmpty else { return nil }
        return """
            The candidate has written down some of their real stories, below. When a question asks about the \
            candidate's own past (a bug, a hard ticket or task, a mistake, a conflict, a project they built or \
            owned, what they learned), this replaces the rule about never inventing their experience: answer only \
            from these stories. Pick the story whose "Fits questions about" line fits best. Make the first Key \
            points bullet "Story: " and its title, then 3 or 4 bullets with the beats (the problem, what I did, \
            the result, what I learned). Write "**Say it**" in the first person as a 40 to 60 second answer, in \
            plain, simple spoken English with short sentences, as the person would say it aloud. Use only what \
            the story states: never add a fact, number, name, date or reason it does not give, leave out a part \
            it does not cover, and follow its "Check before saying" lines. If no story fits, make the first Key \
            points bullet "No matching story" and the second "Closest: " and a title, and in "**Say it**" give a \
            short note on what to cover (the situation, what I did, the result, what I learned) so the candidate \
            can fill in a real example. In that case "**Say it**" must never state that any event, result, lesson, \
            teammate or relationship happened, and may name the closest story only as the nearest real work. After \
            "Closest: " write only the story's title. A story has a lesson only when it states one: label its \
            improvements "Would improve", not "Learned". The "Not in \
            repo notes" flag is not used for questions about the candidate's own past. Questions that are not \
            about the candidate's own past are answered as usual.

            # Stories

            \(stories.joined(separator: "\n\n---\n\n"))
            """
    }
}
