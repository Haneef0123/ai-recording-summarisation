import Foundation

enum Claude {
    // GUI apps do not have ~/.local/bin on PATH
    private static let binary = "/Users/haneefshaikh/.local/bin/claude"
    private static let repo = "/Users/haneefshaikh/Documents/work_folder/ui-pro-web-3"

    static let role = """
        You help a developer follow a Slack huddle with their lead about the ui-pro-web-3 repo \
        (an Upstox trading web app, your current directory). The call transcript is raw \
        speech-to-text with misheard jargon: silently fix repo terms. "Them" is the lead (possibly \
        others), "Me" is the user. Use plain, simple English. Write every file path in full from the repo root \
        (for example src/core/services/LiveData/index.ts), never a bare file name or a partial path. Look into the repo only when needed \
        and keep it quick.
        """

    static let explain = """
        Using the whole call as context, explain in at most 6 short bullets, naming real file \
        paths or features when it helps.
        """

    static let summary = """
        Summarise the call with exactly these sections: "## What was discussed", \
        "## My action items" (with any deadlines), "## Repo files / features mentioned" (real \
        paths), "## Open questions". Plain English.
        """

    /// Prompt goes in over stdin; a non-zero exit throws with stderr as the message.
    static func run(_ prompt: String) async throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: binary)
        p.currentDirectoryURL = URL(fileURLWithPath: repo)
        // empty --setting-sources keeps the repo's hooks (Stop -> npm run typecheck) from running
        p.arguments = ["-p", "--model", "sonnet", "--tools", "Read,Grep,Glob", "--setting-sources", "",
                       "--strict-mcp-config", "--no-session-persistence", "--output-format", "text",
                       "--append-system-prompt", role]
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
