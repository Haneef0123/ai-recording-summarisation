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
        The first line of every reply, before anything else, states what kind of task this is, in this exact \
        form: `kind: build; size: large; confidence: high` or `kind: explain; size: small; confidence: high`. \
        kind is one of: build (write a new component, app or feature), explain (explain given code or predict \
        its output), fix (find or fix a bug in given code), improve (review or improve given code), algo (a \
        data-structure or algorithm problem), concept (a general knowledge question). size is small (one \
        function, under about 30 lines), medium (30 to 100 lines, or 2 to 3 files, or 3 or more requirements) \
        or large (a full machine-coding task of about 45 minutes or more, or several files). confidence is low \
        only when the text is unclear or incomplete. If kind is build and size is large, do not write the \
        solution: give Key points (the approach, 4 bullets) and a two-sentence Say it with no code, because a \
        build plan comes next. After that line, reply in exactly two parts, with no preamble. First "**Key points**": 3 to 5 bullets of at most 8 \
        words each. Then "**Say it**": a 20 to 40 second answer in the first person, as 3 to 5 short spoken \
        sentences that start with a direct one-sentence answer, with no code and no lists. Exception: only if \
        the interviewer asks you to write, implement, fix or solve something in code (for example "write a \
        debounce function"), replace "**Key points**" with "**Code**": one fenced ```javascript block with a \
        complete, working solution (no placeholders or TODOs, comments only where they help), and keep \
        "**Say it**" to 3 to 5 short spoken sentences that walk through the approach and its main trade-off, \
        with no code in it. For every other question, never include code.
        """

    // The task lane: a stronger model that is given time, for a build task the candidate works through step by step.
    static let taskRole = """
        You help a senior front-end developer (React and TypeScript) during a live job interview. They must build \
        something while an interviewer watches. The input is the task, as text or screenshots; it may contain \
        misheard jargon, so fix technical terms silently. Use plain, simple English. Never invent requirements \
        that are not in the task: put doubts under Unclear instead.
        """

    static func taskPlanRequest(screens: Int) -> String {
        let source = screens == 0 ? "" : (screens == 1 ? "The attached image is a screenshot of the task. " : "The attached images are screenshots of the task, in order (each may overlap the one before). ")
        return source + """
            Plan this task. Reply with exactly these sections, with these exact headings, and nothing else.
            ## Understood
            numbered requirements as you read them, saying which are must-have and which are nice to have
            ## Unclear
            bullets, or the word none
            ## Ask the interviewer
            2 or 3 numbered questions that really matter
            ## Approach
            3 to 5 bullets with the main trade-off
            ## Files
            one per line: path | new or edit | what it is for
            ## Steps
            at most 8 steps, one per line, in build order: N. title | path | where, in at most 8 words
            ## Say first
            2 or 3 first-person spoken sentences: restate the task and ask the questions
            No code.
            """
    }

    /// One step of the plan, written on its own, so the first step is ready in seconds and the rest are written
    /// while the candidate works.
    static func taskStepRequest(number: Int, total: Int, title: String, path: String) -> String {
        """
        Now write step \(number) of \(total) only: "\(title)"\(path.isEmpty ? "" : " in \(path)"). Reply with exactly:
        ### \(number). \(title)
        path: the file
        ```tsx
        the code for this step
        ```
        Say: one first-person sentence for this step
        Keep the code short enough to type in a minute or two and leave out comments that do not help. It must \
        work together with the code of the earlier steps, with the same names.
        """
    }

    static let taskWrapUpRequest = """
        The steps are written. Now add these two sections, with these exact headings, and nothing else:
        ## Check
        3 to 6 bullets: edge cases to test and quick tests to run
        ## Talk track
        4 to 6 short first-person sentences to say while writing it.
        """

    /// Given to a fresh process that has to carry on a task another process started.
    static func taskResume(plan: String, written: [String]) -> String {
        "Earlier in this conversation you planned this task:\n\(plan)\n\nThe steps written so far:\n"
            + (written.isEmpty ? "none yet" : written.joined(separator: "\n\n"))
    }

    static func taskChatArguments() -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--model", "opus", "--effort", "high", "--tools", "", "--setting-sources", "", "--strict-mcp-config",
         "--no-session-persistence", "--system-prompt", taskRole]
    }

    /// Five minutes for each question: the stronger model at high effort plans in about 20 s, but writing all the
    /// code of a big task took 144 s in one test, and a bigger one would have passed 180 s.
    static let taskTimeout: Double = 300

    @MainActor static func taskChat() -> ClaudeChat {
        ClaudeChat(executable: binary, arguments: taskChatArguments(), cwd: NSTemporaryDirectory(),
                   environment: quietEnvironment, timeout: taskTimeout)
    }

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
