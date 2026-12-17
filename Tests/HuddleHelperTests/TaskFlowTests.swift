import XCTest
@testable import HuddleHelper

/// The whole flow in the session, with a fake Claude that replays recorded replies: the plan, then one reply per step.
@MainActor
final class TaskFlowTests: XCTestCase {
    private func resultFile(_ text: String) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: ["type": "result", "is_error": false, "result": text])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lane-\(UUID().uuidString).json")
        try (json + Data("\n".utf8)).write(to: url)
        return url.path
    }

    private func lane(_ script: String) -> TaskLane {
        TaskLane(make: { ClaudeChat(executable: "/bin/sh", arguments: ["-c", script], cwd: NSTemporaryDirectory(),
                                    environment: ProcessInfo.processInfo.environment, timeout: 5) })
    }

    private func sessionWithABuildCard() -> Session {
        let session = Session()
        var card = AnswerCard(time: Date(), question: "Build a search box")
        card.text = "kind: build; size: large; confidence: high\n**Key points**\n- Debounce\n**Say it**\nI would build it."
        card.loading = false
        session.cards = [card]
        session.retain(card.id, question: "Build a search box with autocomplete", images: [])
        addTeardownBlock { @MainActor in session.lane.stop() }  // no fake Claude is left running
        return session
    }

    /// plan, step 1, step 2, step 3, the wrap-up, each read when asked.
    private func fullScript(sleepBefore: Int = 0) throws -> String {
        let files = try [TaskPlanTests.stage1, TaskPlanTests.step1, TaskPlanTests.step2, TaskPlanTests.step3, TaskPlanTests.wrapUp].map(resultFile)
        let wait = sleepBefore > 0 ? "sleep \(sleepBefore); " : ""
        return "read line; \(wait)cat '\(files[0])'; read line; cat '\(files[1])'; read line; cat '\(files[2])'; read line; cat '\(files[3])'; read line; cat '\(files[4])'; read line"
    }

    func testThePlanOpensTheTaskAndTheStepsAreWrittenInTheBackground() async throws {
        let session = sessionWithABuildCard()
        session.lane = lane(try fullScript())
        await session.startLiveCoding()

        let planCard = session.cards[1]
        XCTAssertTrue(planCard.isPlan && !planCard.loading)
        XCTAssertEqual(planCard.parts.keyPoints.first, "Debounce hook (src/hooks/useDebounce.ts)")
        XCTAssertNotNil(session.task, "the task opens as soon as the plan is back")
        XCTAssertEqual(session.task?.plan.steps.count, 3)

        await session.stepRunner?.value
        let task = try XCTUnwrap(session.task)
        XCTAssertTrue((0..<task.pageCount).allSatisfy(task.isReady), "every step and the wrap-up were written")
        XCTAssertTrue(task.failed.isEmpty)
        XCTAssertEqual(task.plan.steps[1].path, "src/components/Autocomplete.tsx")
        XCTAssertEqual(task.plan.check.count, 2)
        XCTAssertFalse(session.taskBusy)
        XCTAssertFalse(session.offersPlan(session.cards[0]), "asked for, so no strip")
    }

    func testEndingTheTaskPutsTheSolutionInTheNotesAndClosesIt() async throws {
        let session = sessionWithABuildCard()
        session.lane = lane(try fullScript())
        await session.startLiveCoding()
        await session.stepRunner?.value
        XCTAssertEqual(session.explanations.count, 1)  // the plan

        session.endTask()
        XCTAssertNil(session.task)
        XCTAssertFalse(session.taskBusy)
        XCTAssertEqual(session.explanations.count, 2)
        XCTAssertTrue(session.explanations[1].question.hasPrefix("Solution:"))
        XCTAssertTrue(session.explanations[1].answer.contains("##### 1. Debounce hook"))
        XCTAssertTrue(session.explanations[1].answer.contains("```tsx"))
    }

    func testAFailedPlanBringsTheStripBack() async {
        let session = sessionWithABuildCard()
        session.lane = lane("read line; exit 0")
        await session.startLiveCoding()
        XCTAssertEqual(session.cards.count, 2)
        XCTAssertTrue(session.cards[1].text.hasPrefix("Claude failed"))
        XCTAssertTrue(session.offersPlan(session.cards[0]))  // it can be tried again
        XCTAssertNil(session.task)
        XCTAssertFalse(session.taskBusy)
    }

    func testAStepThatCameBackWithoutCodeIsMarkedAndCanBeTriedAgain() async throws {
        let session = sessionWithABuildCard()
        let files = try [TaskPlanTests.stage1, TaskPlanTests.step1, "I am not sure.", TaskPlanTests.step3, TaskPlanTests.wrapUp, TaskPlanTests.step2].map(resultFile)
        session.lane = lane("read line; cat '\(files[0])'; read line; cat '\(files[1])'; read line; cat '\(files[2])'; read line; cat '\(files[3])'; read line; cat '\(files[4])'; read line; cat '\(files[5])'; read line")
        await session.startLiveCoding()
        await session.stepRunner?.value
        XCTAssertEqual(session.task?.failed, [1], "step 2 had no code")
        XCTAssertTrue(session.task?.isReady(2) == true && session.task?.isReady(3) == true, "the others were not held up")

        session.retry(1)
        await session.stepRunner?.value
        XCTAssertEqual(session.task?.failed, [])
        XCTAssertEqual(session.task?.plan.steps[1].path, "src/components/Autocomplete.tsx")
        XCTAssertFalse(session.taskBusy)
    }

    func testLiveAnswersAreNotBlockedWhileTheStepsAreBeingWritten() async throws {
        let session = sessionWithABuildCard()
        session.lane = lane(try fullScript(sleepBefore: 1))
        let start = Task { await session.startLiveCoding() }
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(session.taskBusy)
        XCTAssertFalse(session.explaining, "the live lane has its own guard")
        await start.value
        await session.stepRunner?.value
    }

    func testASecondTaskIsRefusedWhileOneIsOpen() async throws {
        let session = sessionWithABuildCard()
        session.lane = lane(try fullScript())
        await session.startLiveCoding()
        await session.startLiveCoding()
        XCTAssertEqual(session.notice, "A task is already being worked on.")
        await session.stepRunner?.value
    }

    func testStoppingTheCallEndsTheTask() async throws {
        let session = sessionWithABuildCard()
        session.lane = lane(try fullScript())
        await session.startLiveCoding()
        await session.stepRunner?.value
        session.running = true
        await session.stop()
        XCTAssertNil(session.task)
        XCTAssertTrue(session.explanations.contains { $0.question.hasPrefix("Solution:") })
    }
}
