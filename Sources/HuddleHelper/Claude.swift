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

    /// The candidate's editor compared with the step they are on and the requirements.
    static func taskCheckRequest(plan: TaskPlan, step: Int) -> String {
        let s = plan.steps.indices.contains(step) ? plan.steps[step] : nil
        let requirements = plan.understood.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        let steps = plan.steps.enumerated().map { "\($0.offset + 1). \($0.element.title)" + ($0.element.path.isEmpty ? "" : " | \($0.element.path)") }.joined(separator: "\n")
        let current = s.map { "I am on step \(step + 1): \"\($0.title)\"\($0.path.isEmpty ? "" : " in \($0.path)"). The step's code, as planned:\n```tsx\n\($0.code)\n```\n" } ?? ""
        return """
            The attached image is a screenshot of my editor during the interview. I am working on this task.
            Requirements:
            \(requirements)
            Steps:
            \(steps)
            \(current)
            Compare what the screenshot shows with the step and the requirements. Reply with exactly these sections, \
            with these exact headings, and nothing else:
            ## File
            the file shown in the tab, or unknown
            ## Done
            bullets: what is already right
            ## Differs
            bullets: where it is different from the plan but works the same, or none
            ## Missing
            bullets: what is missing or wrong, including any error message on the screen and its cause, or none
            ## Fix
            a small fenced code block that fixes the most important problem, or the word none
            ## Requirements met
            the numbers of the requirements the visible code already meets, like 1, 3, or none
            ## Ahead
            the number of the last step whose work is already in this code, or none
            Only judge what you can read; if part of the code is cut off, say so under Missing.
            """
    }

    /// A further screen of the task: more requirements, starter code, an error.
    static func taskAddRequest(plan: TaskPlan) -> String {
        let requirements = plan.understood.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return """
            The attached image is another screen of the same task: more requirements, starter code or an error. \
            The requirements so far:
            \(requirements)
            Reply with exactly these sections, with these exact headings, and nothing else:
            ## New requirements
            bullets: requirements or constraints on this screen that are not in the list yet, or none
            ## Notes
            one or two bullets about anything else important on this screen, such as an error and its cause, or none
            """
    }

    /// Text copied from the call's chat during a task: a change to the task, or only a question.
    static func taskRequirementTextRequest(plan: TaskPlan, text: String) -> String {
        let requirements = plan.understood.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return """
            This was copied from the interviewer's chat during the task:
            \(text)
            The requirements so far:
            \(requirements)
            Reply with exactly these sections, with these exact headings, and nothing else:
            ## Kind
            the single word requirement if it adds or changes what must be built, or question if it only asks me something
            ## New requirements
            bullets: requirements or constraints in it that are not in the list yet, or none
            ## Notes
            one bullet about anything else important in it, or none
            """
    }

    /// One sentence the interviewer said aloud during the task: does it change what must be built?
    static func taskSpokenRequest(plan: TaskPlan, line: String) -> String {
        let requirements = plan.understood.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " ")
        return """
            During a live coding interview, the interviewer said this out loud: "\(line)"
            The task requirements so far: \(requirements)
            Does it add or change something I must build or deliver? Questions to me, hints, praise, and small talk do not count. \
            Reply with exactly these sections and nothing else:
            ## Kind
            the single word requirement or other
            ## New requirement
            one short sentence saying what to build, or none
            """
    }

    /// A requirement was added after some steps were typed: what to change in them and the steps still to do.
    static func taskReworkRequest(requirements: [String], plan: TaskPlan, from: Int, seen: CheckResult?) -> String {
        let added = requirements.map { "- \($0)" }.joined(separator: "\n")
        let editor = seen.map { c -> String in
            let lines = (c.done + c.differs + c.missing).prefix(5).joined(separator: "; ")
            return lines.isEmpty ? "" : "My editor was last seen\(c.file.isEmpty ? "" : " (\(c.file))") like this: \(lines).\n"
        } ?? ""
        let progress = from == 0 ? "I have not finished any step yet." : "I have finished steps 1 to \(from) as written above, and I am on step \(from + 1)."
        return """
            The interviewer added \(requirements.count == 1 ? "a requirement" : "requirements"):
            \(added)
            \(progress) \(editor)Rework only what is still to do. Reply with exactly these sections, with these exact headings, and nothing else:
            ## Changes to finished steps
            bullets, or the word none: what in steps 1 to \(from) must change, each with the one-line change
            ## Steps
            the steps from step \(from + 1) on, in build order, one per line: N. title | path | where, in at most 8 words. Keep the numbering from \(from + 1); the whole plan stays at most 8 steps.
            ## Say
            one first-person sentence I can say about the change
            No code.
            """
    }

    /// Several files seen one at a time, checked against each other.
    static func taskWiringRequest(plan: TaskPlan, files: [String]) -> String {
        """
        The attached images are different files of my project, in this order: \(files.joined(separator: ", ")). \
        Check that they fit together: imports and exports (named or default), names, props and their types, and file \
        paths. Reply with exactly this section and nothing else:
        ## Wiring
        bullets: only the mismatches, each with its one-line fix; do not list anything that matches; if everything fits, the single word ok
        """
    }

    static func checkChatArguments() -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--model", "sonnet", "--tools", "", "--setting-sources", "", "--strict-mcp-config",
         "--no-session-persistence", "--system-prompt", taskRole]
    }

    /// A quick process for looking at the editor: each question carries everything it needs, so it can be reused.
    @MainActor static func checkChat() -> ClaudeChat {
        ClaudeChat(executable: binary, arguments: checkChatArguments(), cwd: NSTemporaryDirectory(),
                   environment: quietEnvironment, timeout: 90)
    }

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
    static func chatArguments(knowledge: String?, stories: String? = nil) -> [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--model", "sonnet", "--tools", knowledge == nil ? "" : "Read,Grep,Glob", "--setting-sources", "",
         "--strict-mcp-config", "--no-session-persistence",
         "--system-prompt", "\(interviewRole)\n\n\(knowledge.map { $0 + "\n\n" } ?? "")\(stories.map { $0 + "\n\n" } ?? "")\(fast)"]
    }

    /// One process for the whole call; the answer format is part of its system prompt.
    @MainActor static func interviewChat(knowledge: String?, stories: String? = nil) -> ClaudeChat {
        ClaudeChat(executable: binary, arguments: chatArguments(knowledge: knowledge, stories: stories),
                   cwd: knowledge == nil ? NSTemporaryDirectory() : RepoKnowledge.folder.path,
                   environment: quietEnvironment)
    }

    /// A one-shot call with no tools (the slow fallback, and the summary).
    static func interview(_ prompt: String, model: String, knowledge: String? = nil, stories: String? = nil) async throws -> String {
        try await run(prompt, model: model, system: interviewRole + (knowledge.map { "\n\n" + $0 } ?? "") + (stories.map { "\n\n" + $0 } ?? ""))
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
