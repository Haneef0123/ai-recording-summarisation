import XCTest
@testable import HuddleHelper

/// Looking at the candidate's editor during a task, with a fake Claude that replays recorded replies.
@MainActor
final class TaskCheckTests: XCTestCase {
    private func resultFile(_ text: String) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: ["type": "result", "is_error": false, "result": text])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("look-\(UUID().uuidString).json")
        try (json + Data("\n".utf8)).write(to: url)
        return url.path
    }

    /// A session with a task open on step 1 of 3, a fixed screenshot, and a checker that gives the replies in order.
    /// Each inner list is one process: a look that must start fresh (the wiring check) is the next list.
    private func session(replies: [String], delay: Int = 0, thenFresh: [[String]] = []) throws -> Session {
        let session = Session()
        var plan = TaskPlan.parse(TaskPlanTests.stage1)
        plan.applyStep(0, TaskPlanTests.step1)
        session.task = TaskState(plan: plan, label: "Build it", sourceCard: UUID())
        session.grabWindow = { Data([1, 2, 3]) }
        let wait = delay > 0 ? "sleep \(delay); " : ""
        let scripts = try ([replies] + thenFresh).map { list in
            try list.map(resultFile).map { "read line; \(wait)cat '\($0)'" }.joined(separator: "; ") + "; read line"
        }
        var made = 0
        session.lane = TaskLane(makeChecker: {
            defer { made += 1 }
            return ClaudeChat(executable: "/bin/sh", arguments: ["-c", scripts[min(made, scripts.count - 1)]], cwd: NSTemporaryDirectory(),
                              environment: ProcessInfo.processInfo.environment, timeout: 5)
        })
        addTeardownBlock { @MainActor in session.lane.stop() }
        return session
    }

    func testCheckingShowsWhatIsRightWhatDiffersAndWhatIsMissing() async throws {
        let s = try session(replies: [CheckResultTests.reply])
        await s.checkMyCode()
        let r = try XCTUnwrap(s.task?.lastCheck)
        XCTAssertEqual(r.missing, ["No aria-label on the stars."])
        XCTAssertEqual(r.step, 0)
        XCTAssertEqual(s.task?.met, [1, 2], "the requirements it met are ticked")
        XCTAssertEqual(s.task?.seenFiles, ["src/StarRating.tsx"])
        XCTAssertEqual(s.task?.checks.count, 1)
        XCTAssertNil(s.task?.lookingAt)
        XCTAssertFalse(s.checkBusy)
    }

    func testBeingAheadOffersAJumpAndTakingItMovesThePlan() async throws {
        let s = try session(replies: [CheckResultTests.reply])  // ahead: 2
        await s.checkMyCode()
        XCTAssertEqual(s.task?.offersJump, true)
        s.jumpAhead()
        XCTAssertEqual(s.task?.done, [0, 1])
        XCTAssertEqual(s.task?.current, 2)
    }

    func testAScreenItCannotReadIsSaidSoAndShowsNothing() async throws {
        let s = try session(replies: ["I can't see any code."])
        await s.checkMyCode()
        XCTAssertNil(s.task?.lastCheck)
        XCTAssertEqual(s.notice, "Could not read that screen. Bring the editor to the front and try again.")
    }

    func testAFailedCaptureIsReportedAndLeavesNothingBusy() async throws {
        let s = try session(replies: [])
        struct NoWindow: LocalizedError { var errorDescription: String? { "No other window to read." } }
        s.grabWindow = { throw NoWindow() }
        await s.checkMyCode()
        XCTAssertEqual(s.notice, "No other window to read.")
        XCTAssertFalse(s.checkBusy)
        XCTAssertNil(s.task?.lookingAt)
    }

    func testAScreenAddedToTheTaskAddsNewRequirementsOnly() async throws {
        let s = try session(replies: ["## New requirements\n- The rating must support half stars.\n- " + (TaskPlan.parse(TaskPlanTests.stage1).understood[0]) + "\n## Notes\n- An error says value is undefined."])
        let before = s.task?.plan.understood.count ?? 0
        await s.addToTask()
        XCTAssertEqual(s.task?.plan.understood.count, before + 1, "a requirement already in the list is not added twice")
        XCTAssertEqual(s.task?.plan.understood.last, "The rating must support half stars.")
        XCTAssertEqual(s.task?.screenNotes, ["An error says value is undefined."])
        XCTAssertEqual(s.notice, "Requirements updated: 1 added.")
    }

    func testAScreenWithNothingNewSaysSo() async throws {
        let s = try session(replies: ["## New requirements\nnone\n## Notes\nnone"])
        await s.addToTask()
        XCTAssertEqual(s.notice, "Nothing new on that screen.")
    }

    func testTheKeysLookAtTheEditorDuringATask() async throws {
        let s = try session(replies: [CheckResultTests.reply, "## New requirements\n- Half stars.\n## Notes\nnone"])
        await s.askFromScreen()  // the plain press checks
        XCTAssertNotNil(s.task?.lastCheck)
        await s.askFromScreen(add: true)  // with Shift it adds the screen
        XCTAssertTrue(s.task?.plan.understood.contains("Half stars.") == true)
    }

    func testTheFilesFitTogetherOrTheMismatchIsListed() async throws {
        let other = CheckResultTests.reply.replacingOccurrences(of: "src/StarRating.tsx", with: "src/App.tsx")
        // the two looks share a process; each wiring check starts a fresh one
        let s = try session(replies: [CheckResultTests.reply, other],
                            thenFresh: [["## Wiring\n- App imports { StarRating } but it is a default export."], ["## Wiring\nok"]])
        await s.checkWiring()
        XCTAssertEqual(s.notice, "Check at least two files first, one at a time.")
        await s.checkMyCode(); await s.checkMyCode()
        XCTAssertEqual(s.task?.seenFiles, ["src/StarRating.tsx", "src/App.tsx"])
        await s.checkWiring()
        XCTAssertEqual(s.task?.wiring, ["App imports { StarRating } but it is a default export."])
        await s.checkWiring()
        XCTAssertEqual(s.task?.wiring, [], "an empty list means the files fit")
    }

    func testOnlyTheLastFourFilesAreKept() async throws {
        let replies = (1...6).map { CheckResultTests.reply.replacingOccurrences(of: "src/StarRating.tsx", with: "src/file\($0).tsx") }
        let s = try session(replies: replies)
        for _ in 1...6 { await s.checkMyCode() }
        XCTAssertEqual(s.task?.seenFiles, ["src/file3.tsx", "src/file4.tsx", "src/file5.tsx", "src/file6.tsx"])
    }

    func testACheckOrAnAnswerShownOverTheTaskIsPutAwayBeforeMovingOn() async throws {
        let s = try session(replies: [CheckResultTests.reply])
        await s.checkMyCode()
        s.nextStep()
        XCTAssertNil(s.task?.lastCheck)
        XCTAssertEqual(s.task?.current, 0, "the first press only puts the check away")
        s.nextStep()
        XCTAssertEqual(s.task?.current, 1)
    }

    func testASecondLookIsRefusedWhileOneRuns() async throws {
        let s = try session(replies: [CheckResultTests.reply], delay: 1)
        let first = Task { await s.checkMyCode() }
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(s.task?.lookingAt, "Checking your code")
        await s.addToTask()
        XCTAssertEqual(s.notice, "Already looking at your screen.")
        await first.value
    }

    func testEndingTheTaskForgetsTheLooks() async throws {
        let s = try session(replies: [CheckResultTests.reply])
        await s.checkMyCode()
        s.endTask()
        XCTAssertNil(s.task)
        await s.checkMyCode()  // nothing to check without a task
        XCTAssertNil(s.task)
    }
}
