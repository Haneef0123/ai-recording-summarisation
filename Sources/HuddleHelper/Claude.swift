import Foundation

enum Claude {
    // GUI apps do not have ~/.local/bin on PATH
    private static let binary = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/claude").path

    static let interviewRole = """
        You quietly help a senior front-end developer (React and TypeScript) during a live job interview. \
        The transcript is raw speech-to-text with misheard jargon: silently fix technical terms. "Them" is \
        the interviewer and "Me" is the candidate, but on a speakerphone the interviewer can appear as "Me", \
        so judge by content. Answer at senior level: correct and concrete, with trade-offs where they matter. \
        Use plain, simple English that sounds natural when spoken. Never invent the candidate's own \
        experience, employers, projects or numbers: for a question about their past ("tell me about a \
        time..."), say what is being asked and give a short structure they can fill with a real story.
        """

    static let fast = """
        Reply in exactly two parts, with no preamble. First "**Key points**": 3 to 5 bullets of at most 8 \
        words each. Then "**Say it**": a 20 to 40 second answer in the first person, as 3 to 5 short spoken \
        sentences that start with a direct one-sentence answer, with no code and no lists. Exception: only if \
        the interviewer asks you to write, implement, fix or solve something in code (for example "write a \
        debounce function"), replace "**Key points**" with "**Code**": one fenced ```javascript block with a \
        complete, working solution (no placeholders or TODOs, comments only where they help), and keep \
        "**Say it**" to 3 to 5 short spoken sentences that walk through the approach and its main trade-off, \
        with no code in it. For every other question, never include code.
        """

    static let interviewSummary = """
        Summarise this interview with exactly these sections: "## Questions asked" (one line each, with a \
        short note on how the answer went if the candidate answered), "## Topics to revise", \
        "## Open points". Plain English.
        """

    // update checks, telemetry and other background traffic cost about 3 s of every call (6.6 s -> 3.4 s)
    private static let quietEnvironment = ProcessInfo.processInfo.environment.merging([
        "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_AUTOUPDATER": "1",
        "DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1"]) { _, new in new }

    /// The arguments of the long-running process. With repo notes it may read them (Read, Grep, Glob, from the
    /// notes folder only); without, it has no tools.
    static func chatArguments(knowledge: String?) -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--model", "sonnet", "--tools", knowledge == nil ? "" : "Read,Grep,Glob", "--setting-sources", "",
         "--strict-mcp-config", "--no-session-persistence",
         "--system-prompt", "\(interviewRole)\n\n\(knowledge.map { $0 + "\n\n" } ?? "")\(fast)"]
    }

    /// One process for the whole call; the answer format is part of its system prompt.
    @MainActor static func interviewChat(knowledge: String?) -> ClaudeChat {
        ClaudeChat(executable: binary, arguments: chatArguments(knowledge: knowledge),
                   cwd: knowledge == nil ? NSTemporaryDirectory() : RepoKnowledge.folder.path,
                   environment: quietEnvironment)
    }

    /// A one-shot call with no tools (the slow fallback, and the summary).
    static func interview(_ prompt: String, model: String, knowledge: String? = nil) async throws -> String {
        try await run(prompt, model: model, system: interviewRole + (knowledge.map { "\n\n" + $0 } ?? ""))
    }

    /// Prompt goes in over stdin; a non-zero exit throws with stderr as the message.
    private static func run(_ prompt: String, model: String, system: String) async throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        p.currentDirectoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
        p.arguments = ["-p", "--model", model, "--tools", "", "--setting-sources", "",
                       "--strict-mcp-config", "--no-session-persistence", "--output-format", "text",
                       "--append-system-prompt", system]
        p.environment = quietEnvironment
        let (inp, out, err) = (Pipe(), Pipe(), Pipe())
        p.standardInput = inp
        p.standardOutput = out
        p.standardError = err
        // both pipes are drained concurrently, so neither can block the other
        let outTask = Task.detached { out.fileHandleForReading.readDataToEndOfFile() }
        let errTask = Task.detached { err.fileHandleForReading.readDataToEndOfFile() }
        let status: Int32 = try await withCheckedThrowingContinuation { c in
            p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
            do {
                try p.run()
                Task.detached {
                    try? inp.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
                    try? inp.fileHandleForWriting.close()
                }
            } catch {
                for pipe in [out, err] { try? pipe.fileHandleForWriting.close() }  // lets the readers finish
                c.resume(throwing: error)
            }
        }
        let text = String(decoding: await outTask.value, as: UTF8.self)
        let errText = String(decoding: await errTask.value, as: UTF8.self)
        guard status == 0 else {
            throw NSError(domain: "claude", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: errText.isEmpty ? text : errText])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
