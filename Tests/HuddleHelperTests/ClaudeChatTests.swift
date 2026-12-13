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
