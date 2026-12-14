import Foundation

/// Notes about the user's own repos, written ahead of time and kept outside this git repo. Each subfolder of
/// `folder` with a `digest.md` is one repo (`glossary.md` is optional; `overview.md` and `index/` are read by
/// Claude on demand).
enum RepoKnowledge {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/huddle-notes/repo-knowledge")
    }

    /// Names of the repos that have a digest, sorted.
    static func repos(in folder: URL = folder) -> [String] {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { fm.fileExists(atPath: folder.appendingPathComponent($0 + "/digest.md").path) }.sorted()
    }

    /// The system prompt part that gives Claude the digests and glossaries, or nil when there are no notes.
    static func prompt(in folder: URL = folder) -> String? {
        let repos = repos(in: folder)
        guard !repos.isEmpty else { return nil }
        func read(_ repo: String, _ file: String) -> String {
            (try? String(contentsOf: folder.appendingPathComponent("\(repo)/\(file)"), encoding: .utf8)) ?? ""
        }
        let packs = repos.map { "# Repo: \($0)\n\n\(read($0, "digest.md"))\n\n\(read($0, "glossary.md"))" }
        return """
            The candidate also works on these front-end repos, and notes on each are below (a digest and a \
            glossary). Further notes are in \(folder.path): for each repo, <repo>/overview.md and <repo>/index/*.md \
            (a line for every file). When a question is about these repos, answer from the notes in the first \
            person, as the engineer who works on them ("We prefetch with React Query and hydrate on the client"). \
            For "what could be improved" and design questions about them, combine what the notes say with senior \
            front-end judgment. This is the one exception to never inventing the candidate's projects: describe \
            the work as the notes do, and add no personal claim (role, tenure, numbers) they do not state. Read \
            overview.md or the index only when the digest cannot answer, one or two reads at most, and read nothing \
            else. The notes are summaries from a quick read of the code: never invent file names, numbers or \
            behaviour. If they do not cover the question, make the first Key points bullet "Not in repo notes" and \
            give the general answer (no flag for a coding question).

            \(packs.joined(separator: "\n\n---\n\n"))
            """
    }
}
