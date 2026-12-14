import Foundation

/// A Claude process of its own for build tasks, so a slow task never holds up the live answers. Every new task
/// gets a fresh process; the plan and the solution are two questions in the same conversation.
@MainActor
final class TaskLane {
    private var chat: ClaudeChat?
    private let make: @MainActor () -> ClaudeChat
    private var checker: ClaudeChat?
    private let makeChecker: @MainActor () -> ClaudeChat

    init(make: (@MainActor () -> ClaudeChat)? = nil, makeChecker: (@MainActor () -> ClaudeChat)? = nil) {
        self.make = make ?? { Claude.taskChat() }
        self.makeChecker = makeChecker ?? { Claude.checkChat() }
    }

    var alive: Bool { chat?.alive ?? false }
    private var stopped = false  // the task was ended on purpose, so nothing more is started for it

    func stop() {
        stopped = true
        stopMain()
        checker?.stop()
        checker = nil
    }

    private func stopMain() {
        chat?.stop()
        chat = nil
    }

    /// A look at the candidate's screen, in a quick process of its own so it is not queued behind the steps being
    /// written. The process is reused for a few looks, then replaced so its conversation stays small; one that fails
    /// is replaced and the question asked once more.
    /// `fresh` starts a process that has seen none of the earlier looks, so they cannot colour the answer.
    func check(_ prompt: String, images: [Data], fresh: Bool = false) async throws -> String {
        if fresh { checker?.stop(); checker = nil }
        do { return try await askChecker(prompt, images) }
        catch { checker?.stop(); checker = nil; return try await askChecker(prompt, images) }
    }

    private func askChecker(_ prompt: String, _ images: [Data]) async throws -> String {
        if let c = checker, !c.alive || c.turns >= 6 { c.stop(); checker = nil }
        if checker == nil {
            let next = makeChecker()
            try next.start()
            checker = next
        }
        return try await checker!.ask(prompt, images: images)
    }

    /// Stage 1 for a task given as text or as screenshots. A failed process is replaced and the question asked once more.
    func plan(task: String?, images: [Data]) async throws -> String {
        stopped = false  // a new task
        checker?.stop()  // a new task starts without the last one's looks
        checker = nil
        let prompt = (task.map { "Task: \($0)\n\n" } ?? "") + Claude.taskPlanRequest(screens: images.count)
        do { return try await ask(prompt, images) }
        catch { return try await ask(prompt, images) }
    }

    /// One step. If the process is gone or fails, a fresh one is told the plan and the steps written so far
    /// (`context`) and asked once.
    func solveStep(_ number: Int, of total: Int, title: String, path: String, context: @autoclosure () -> String) async throws -> String {
        try await carryOn(Claude.taskStepRequest(number: number, total: total, title: title, path: path), context: context())
    }

    func rework(_ request: String, context: @autoclosure () -> String) async throws -> String {
        try await carryOn(request, context: context())
    }

    func wrapUp(context: @autoclosure () -> String) async throws -> String {
        try await carryOn(Claude.taskWrapUpRequest, context: context())
    }

    private func carryOn(_ request: String, context: String) async throws -> String {
        if let chat, chat.alive {
            do { return try await chat.ask(request) } catch {}
        }
        // a process that was stopped on purpose is not replaced: the task is over
        guard !stopped, !Task.isCancelled else { throw ChatError.dead }
        return try await ask(context + "\n\n" + request, [])
    }

    private func ask(_ prompt: String, _ images: [Data]) async throws -> String {
        stopMain()
        let next = make()
        try next.start()
        chat = next
        return try await next.ask(prompt, images: images)
    }
}
