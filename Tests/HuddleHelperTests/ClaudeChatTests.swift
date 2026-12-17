import XCTest
@testable import HuddleHelper

/// A shell script stands in for `claude`: it reads one line per question and prints stream-json events.
@MainActor
final class ClaudeChatTests: XCTestCase {
    private func chat(_ script: String, timeout: Double = 5) throws -> ClaudeChat {
        let chat = ClaudeChat(executable: "/bin/sh", arguments: ["-c", script], cwd: NSTemporaryDirectory(),
                              environment: ProcessInfo.processInfo.environment, timeout: timeout)
        try chat.start()
        return chat
    }

    private let counter = #"n=0; while IFS= read -r line; do n=$((n+1)); printf '{"type":"result","is_error":false,"result":"reply %s"}\n' $n; done"#

    func testKeepsOneProcessAcrossQuestions() async throws {
        let chat = try chat(counter)
        let first = try await chat.ask("one")
        let second = try await chat.ask("two")
        XCTAssertEqual([first, second], ["reply 1", "reply 2"])  // the same process counted both
        XCTAssertTrue(chat.alive)
        chat.stop()
    }

    /// Foundation reads every pipe through one shared queue, so one chat that was waiting could starve the next.
    func testAChatThatIsWaitingDoesNotBlockAnotherChat() async throws {
        let waiting = try chat("sleep 30")  // alive, and never prints anything
        let busy = try chat(counter, timeout: 3)
        let reply = try await busy.ask("hello")
        XCTAssertEqual(reply, "reply 1")
        waiting.stop()
        busy.stop()
    }

    func testSeveralChatsAnswerAtTheSameTime() async throws {
        let chats = try (0..<4).map { _ in try chat(counter, timeout: 3) }
        let replies = try await withThrowingTaskGroup(of: String.self) { group in
            for c in chats { group.addTask { @MainActor in try await c.ask("x") } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        XCTAssertEqual(replies, ["reply 1", "reply 1", "reply 1", "reply 1"])
        chats.forEach { $0.stop() }
    }

    func testQuestionsAskedTogetherRunOneAtATime() async throws {
        let chat = try chat(counter)
        async let a = chat.ask("a")
        async let b = chat.ask("b")
        let both = try await [a, b]
        XCTAssertEqual(Set(both), ["reply 1", "reply 2"])
        chat.stop()
    }

    func testSkipsEventsThatAreNotTheResult() async throws {
        let chat = try chat(#"read line; echo '{"type":"system","subtype":"init"}'; echo 'not json'; echo '{"type":"assistant"}'; echo '{"type":"result","is_error":false,"result":"done"}'; read line"#)
        let reply = try await chat.ask("q")
        XCTAssertEqual(reply, "done")
        chat.stop()
    }

    func testErrorResultThrows() async throws {
        let chat = try chat(#"read line; echo '{"type":"result","is_error":true,"result":"boom"}'; read line"#)
        do { _ = try await chat.ask("q"); XCTFail("should throw") }
        catch ChatError.claude(let message) { XCTAssertEqual(message, "boom") }
        chat.stop()
    }

    func testProcessThatExitsFailsThisAndLaterQuestions() async throws {
        let chat = try chat("read line; exit 0")
        do { _ = try await chat.ask("q"); XCTFail("should throw") } catch {}
        XCTAssertFalse(chat.alive)
        do { _ = try await chat.ask("again"); XCTFail("should throw") }
        catch ChatError.dead {}
    }

    func testSilentProcessTimesOutAndIsStopped() async throws {
        let chat = try chat("sleep 5", timeout: 0.3)
        do { _ = try await chat.ask("q"); XCTFail("should throw") }
        catch ChatError.timeout {}
        XCTAssertFalse(chat.alive)  // a late reply would answer the wrong question, so it is stopped
    }
}
