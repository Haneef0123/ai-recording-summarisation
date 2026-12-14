import XCTest
@testable import HuddleHelper

/// Shell scripts stand in for `claude`: they read one line per question and print stream-json events.
@MainActor
final class TaskLaneTests: XCTestCase {
    private let counter = #"n=0; while IFS= read -r line; do n=$((n+1)); printf '{"type":"result","is_error":false,"result":"reply %s"}\n' $n; done"#

    private func chat(_ script: String, timeout: Double = 5) -> ClaudeChat {
        ClaudeChat(executable: "/bin/sh", arguments: ["-c", script], cwd: NSTemporaryDirectory(),
                   environment: ProcessInfo.processInfo.environment, timeout: timeout)
    }

    func testThePlanAndEachStepAreQuestionsInOneProcess() async throws {
        let lane = TaskLane(make: { self.chat(self.counter) })
        let plan = try await lane.plan(task: "Build a search box", images: [])
        let one = try await lane.solveStep(1, of: 2, title: "A", path: "a.ts", context: "unused")
        let two = try await lane.solveStep(2, of: 2, title: "B", path: "b.ts", context: "unused")
        let end = try await lane.wrapUp(context: "unused")
        XCTAssertEqual([plan, one, two, end], ["reply 1", "reply 2", "reply 3", "reply 4"])  // one process counted all four
        lane.stop()
    }

    private let sayWhatItWasGiven = #"while IFS= read -r line; do case "$line" in *"Earlier in this conversation"*) r=with-context;; *) r=plain;; esac; printf '{"type":"result","is_error":false,"result":"%s"}\n' $r; done"#

    func testAStepAfterTheProcessDiedIsGivenTheContextOnAFreshOne() async throws {
        var made = 0
        let first = #"read line; printf '{"type":"result","is_error":false,"result":"plan"}\n'; read line; exit 0"#
        let lane = TaskLane(make: { made += 1; return self.chat(made == 1 ? first : self.sayWhatItWasGiven) })
        _ = try await lane.plan(task: "x", images: [])
        let step = try await lane.solveStep(1, of: 1, title: "A", path: "a.ts", context: "Earlier in this conversation you planned it")
        XCTAssertEqual(step, "with-context")
        XCTAssertEqual(made, 2)
        lane.stop()
    }

    func testAStepWithNoProcessAtAllStartsOneWithTheContext() async throws {
        let lane = TaskLane(make: { self.chat(self.sayWhatItWasGiven) })
        let step = try await lane.solveStep(2, of: 3, title: "B", path: "b.ts", context: "Earlier in this conversation you planned it")
        XCTAssertEqual(step, "with-context")
        lane.stop()
    }

    func testAStepThatStillFailsIsReported() async {
        let lane = TaskLane(make: { self.chat("read line; exit 0") })
        do { _ = try await lane.solveStep(1, of: 1, title: "A", path: "", context: "c"); XCTFail("should throw") } catch {}
    }

    func testANewTaskGetsAFreshProcess() async throws {
        let lane = TaskLane(make: { self.chat(self.counter) })
        _ = try await lane.plan(task: "one", images: [])
        let again = try await lane.plan(task: "two", images: [])
        XCTAssertEqual(again, "reply 1")  // the counter started over
        lane.stop()
    }

    func testAFailedProcessIsReplacedAndTheQuestionAskedOnceMore() async throws {
        var made = 0
        let lane = TaskLane(make: { made += 1; return self.chat(made == 1 ? "read line; exit 0" : self.counter) })
        let reply = try await lane.plan(task: "x", images: [Data([1])])
        XCTAssertEqual(reply, "reply 1")
        XCTAssertEqual(made, 2)
        lane.stop()
    }

    func testTwoFailuresAreReported() async {
        var made = 0
        let lane = TaskLane(make: { made += 1; return self.chat("read line; exit 0") })
        do { _ = try await lane.plan(task: "x", images: []); XCTFail("should throw") } catch {}
        XCTAssertEqual(made, 2)  // one retry, not more
    }

    func testTheLaneUsesTheStrongerModelAtHighEffortWithNoTools() {
        let args = Claude.taskChatArguments()
        func value(after flag: String) -> String? { args.firstIndex(of: flag).map { args[$0 + 1] } }
        XCTAssertEqual(value(after: "--model"), "opus")
        XCTAssertEqual(value(after: "--effort"), "high")
        XCTAssertEqual(value(after: "--tools"), "")
    }

    func testAnImageGoesWithThePlanQuestion() async throws {
        let script = #"while IFS= read -r line; do n=$(printf '%s' "$line" | grep -o '"type":"image"' | wc -l | tr -d ' '); printf '{"type":"result","is_error":false,"result":"images %s"}\n' $n; done"#
        let lane = TaskLane(make: { self.chat(script) })
        let reply = try await lane.plan(task: nil, images: [Data([1]), Data([2])])
        XCTAssertEqual(reply, "images 2")
        lane.stop()
    }
}
