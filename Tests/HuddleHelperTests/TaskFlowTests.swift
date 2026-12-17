import XCTest
@testable import HuddleHelper

/// The whole plan-then-solve flow in the session, with a fake Claude that replays two recorded replies.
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

    private func sessionWithABuildCard() -> (Session, AnswerCard) {
        let session = Session()
        var card = AnswerCard(time: Date(), question: "Build a search box")
        card.text = "kind: build; size: large; confidence: high\n**Key points**\n- Debounce\n**Say it**\nI would build it."
        card.loading = false
        session.cards = [card]
        session.retain(card.id, question: "Build a search box with autocomplete", images: [])
        addTeardownBlock { @MainActor in session.lane.stop() }  // no fake Claude is left running
        return (session, card)
    }

    func testThePlanAndTheSolutionArriveAsTwoCards() async throws {
        let (session, source) = sessionWithABuildCard()
        let plan = try resultFile(TaskPlanTests.stage1), solution = try resultFile(TaskPlanTests.stage2)
        session.lane = lane("read line; cat '\(plan)'; read line; cat '\(solution)'; read line")
        await session.planBuild()

        XCTAssertEqual(session.cards.count, 3)
        let (planCard, solutionCard) = (session.cards[1], session.cards[2])
        XCTAssertTrue(planCard.isPlan && solutionCard.isPlan)
        XCTAssertFalse(planCard.loading || solutionCard.loading)
        XCTAssertEqual(planCard.parts.keyPoints.first, "Debounce hook (src/hooks/useDebounce.ts)")
        XCTAssertTrue(solutionCard.parts.code?.contains("useDebounce<T>") == true)
        XCTAssertEqual(session.taskPlan?.hasSolution, true)
        XCTAssertEqual(session.explanations.map(\.question).count, 2)  // both are in the notes
        XCTAssertTrue(session.explanations[0].answer.contains("#### Understood"), "headings sit inside the note's sections")
        XCTAssertFalse(session.taskBusy)
        XCTAssertFalse(session.offersPlan(session.cards[0]), "asked for, so no strip")
        XCTAssertEqual(session.cards[0].id, source.id)
    }

    func testAFailedPlanBringsTheStripBack() async {
        let (session, _) = sessionWithABuildCard()
        session.lane = lane("read line; exit 0")
        await session.planBuild()
        XCTAssertEqual(session.cards.count, 2)
        XCTAssertTrue(session.cards[1].text.hasPrefix("Claude failed"))
        XCTAssertTrue(session.offersPlan(session.cards[0]))  // it can be tried again
        XCTAssertFalse(session.taskBusy)
    }

    func testAFailedSolutionKeepsThePlanAndBringsTheStripBack() async throws {
        let (session, _) = sessionWithABuildCard()
        let plan = try resultFile(TaskPlanTests.stage1)
        session.lane = lane("read line; cat '\(plan)'; read line; exit 0")
        await session.planBuild()
        XCTAssertEqual(session.cards.count, 3)
        XCTAssertEqual(session.cards[1].parts.keyPoints.first, "Debounce hook (src/hooks/useDebounce.ts)")
        XCTAssertTrue(session.cards[2].text.hasPrefix("Claude failed"))
        XCTAssertTrue(session.offersPlan(session.cards[0]))
    }

    func testLiveAnswersAreNotBlockedWhileATaskRuns() async throws {
        let (session, _) = sessionWithABuildCard()
        let plan = try resultFile(TaskPlanTests.stage1), solution = try resultFile(TaskPlanTests.stage2)
        session.lane = lane("read line; sleep 1; cat '\(plan)'; read line; cat '\(solution)'; read line")
        let task = Task { await session.planBuild() }
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(session.taskBusy)
        XCTAssertFalse(session.explaining, "the live lane has its own guard")
        await task.value
    }

    func testASecondTaskIsRefusedWhileOneRuns() async throws {
        let (session, _) = sessionWithABuildCard()
        let plan = try resultFile(TaskPlanTests.stage1), solution = try resultFile(TaskPlanTests.stage2)
        session.lane = lane("read line; sleep 1; cat '\(plan)'; read line; cat '\(solution)'; read line")
        let first = Task { await session.planBuild() }
        try await Task.sleep(nanoseconds: 400_000_000)
        await session.planBuild()
        XCTAssertEqual(session.notice, "A task is already being worked on.")
        await first.value
    }
}
