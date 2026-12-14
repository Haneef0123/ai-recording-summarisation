import Foundation

/// A Claude process of its own for build tasks, so a slow task never holds up the live answers. Every new task
/// gets a fresh process; the plan and the solution are two questions in the same conversation.
@MainActor
final class TaskLane {
    private var chat: ClaudeChat?
    private let make: @MainActor () -> ClaudeChat

    init(make: (@MainActor () -> ClaudeChat)? = nil) { self.make = make ?? { Claude.taskChat() } }

    var alive: Bool { chat?.alive ?? false }

    func stop() {
        chat?.stop()
        chat = nil
    }

    /// Stage 1 for a task given as text or as screenshots. A failed process is replaced and the question asked once more.
    func plan(task: String?, images: [Data]) async throws -> String {
        let prompt = (task.map { "Task: \($0)\n\n" } ?? "") + Claude.taskPlanRequest(screens: images.count)
        do { return try await ask(prompt, images) }
        catch { return try await ask(prompt, images) }
    }

    /// One step. If the process is gone or fails, a fresh one is told the plan and the steps written so far
    /// (`context`) and asked once.
    func solveStep(_ number: Int, of total: Int, title: String, path: String, context: @autoclosure () -> String) async throws -> String {
        try await carryOn(Claude.taskStepRequest(number: number, total: total, title: title, path: path), context: context())
    }

    func wrapUp(context: @autoclosure () -> String) async throws -> String {
        try await carryOn(Claude.taskWrapUpRequest, context: context())
    }

    private func carryOn(_ request: String, context: String) async throws -> String {
        if let chat, chat.alive {
            do { return try await chat.ask(request) } catch {}
        }
        return try await ask(context + "\n\n" + request, [])
    }

    private func ask(_ prompt: String, _ images: [Data]) async throws -> String {
        stop()
        let next = make()
        try next.start()
        chat = next
        return try await next.ask(prompt, images: images)
    }
}
