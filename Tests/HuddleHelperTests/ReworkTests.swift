import XCTest
@testable import HuddleHelper

/// A requirement is added in the middle of a task: the steps still to do are reworked, the ones typed are not.
@MainActor
final class ReworkTests: XCTestCase {
    static let reply = """
        ## Changes to finished steps
        - Step 1: let the hook take a number or a string.

        ## Steps
        2. Half-step helper | src/components/Autocomplete.tsx | helper above the component
        3. Wire it in | src/App.tsx | render it with the new prop

        ## Say
        "Half steps change the value, so I will adjust the hook first."
        """

    private func resultFile(_ text: String) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: ["type": "result", "is_error": false, "result": text])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rw-\(UUID().uuidString).json")
        try (json + Data("\n".utf8)).write(to: url)
        return url.path
    }

    private func script(_ replies: [String]) throws -> String {
        try replies.map { "read line; cat '\(try resultFile($0))'" }.joined(separator: "; ") + "; read line"
    }

    private func chat(_ script: String) -> ClaudeChat {
        ClaudeChat(executable: "/bin/sh", arguments: ["-c", script], cwd: NSTemporaryDirectory(),
                   environment: ProcessInfo.processInfo.environment, timeout: 5)
    }

    /// A task of 3 steps with step 1 typed and the candidate on step 2; the lane answers with `replies` in order.
    private func session(lane replies: [String] = [], checker: [String] = []) throws -> Session {
        let s = Session()
        var plan = TaskPlan.parse(TaskPlanTests.stage1)
        plan.applyStep(0, TaskPlanTests.step1)
        var state = TaskState(plan: plan, label: "Build it", sourceCard: UUID())
        state.current = 1
        state.done = [0]
        s.task = state
        let laneScript = try script(replies), checkScript = try script(checker)
        s.lane = TaskLane(make: { self.chat(laneScript) }, makeChecker: { self.chat(checkScript) })
        addTeardownBlock { @MainActor in s.lane.stop() }
        return s
    }

    func testTheReplyIsReadIntoEditsStepsAndASentence() {
        let r = Rework.parse(Self.reply)
        XCTAssertEqual(r.edits, ["Step 1: let the hook take a number or a string."])
        XCTAssertEqual(r.steps.map(\.title), ["Half-step helper", "Wire it in"])
        XCTAssertEqual(r.steps[0].path, "src/components/Autocomplete.tsx")
        XCTAssertEqual(r.steps[0].place, "helper above the component")
        XCTAssertEqual(r.say, "Half steps change the value, so I will adjust the hook first.")
    }

    func testNoChangeToFinishedStepsIsEmptyAndAMissingStepsSectionGivesNoSteps() {
        XCTAssertEqual(Rework.parse("## Changes to finished steps\nnone\n## Steps\n4. Do it | a.ts | here").edits, [])
        XCTAssertTrue(Rework.parse("I could not do that.").steps.isEmpty)
    }

    func testApplyingKeepsTheTypedStepsReplacesTheRestAndClearsTheClosingChecks() {
        var plan = TaskPlan.parse(TaskPlanTests.stage1)
        plan.applyStep(0, TaskPlanTests.step1)
        plan.applyStep(1, TaskPlanTests.step2)
        plan.check = ["Test it"]
        plan.talkTrack = ["I would say this."]
        plan.applyRework(Rework.parse(Self.reply), from: 1, requirements: ["Half stars."])
        XCTAssertEqual(plan.steps.map(\.title), ["Debounce hook", "Half-step helper", "Wire it in"])
        XCTAssertFalse(plan.steps[0].code.isEmpty, "the typed step keeps its code")
        XCTAssertTrue(plan.steps[1].code.isEmpty && plan.steps[2].code.isEmpty, "the new ones are written again")
        XCTAssertTrue(plan.check.isEmpty && plan.talkTrack.isEmpty)
        XCTAssertTrue(plan.rawPlan.contains("Requirements added later: Half stars."))
        XCTAssertTrue(plan.rawPlan.contains("2. Half-step helper | src/components/Autocomplete.tsx"), "a fresh process is told the new steps")
    }

    func testTheRequestSaysWhatIsFinishedAndWhatWasAdded() throws {
        var plan = TaskPlan.parse(TaskPlanTests.stage1)
        plan.applyStep(0, TaskPlanTests.step1)
        let r = Claude.taskReworkRequest(requirements: ["Half stars."], plan: plan, from: 1, seen: nil)
        XCTAssertTrue(r.contains("- Half stars."))
        XCTAssertTrue(r.contains("I have finished steps 1 to 1"))
        XCTAssertTrue(r.contains("from step 2 on"))
        XCTAssertTrue(Claude.taskReworkRequest(requirements: ["A", "B"], plan: plan, from: 0, seen: nil).contains("I have not finished any step yet."))
        var seen = CheckResult(step: 0, time: Date())
        seen.file = "src/a.tsx"
        seen.missing = ["no aria-label"]
        XCTAssertTrue(Claude.taskReworkRequest(requirements: ["X"], plan: plan, from: 1, seen: seen).contains("src/a.tsx"))
    }

    func testCopiedTextThatIsAQuestionIsRecognised() {
        XCTAssertTrue(AddedScreen.parse("## Kind\nquestion\n## New requirements\nnone").isQuestion)
        let r = AddedScreen.parse("## Kind\nrequirement\n## New requirements\n- Half stars.")
        XCTAssertFalse(r.isQuestion)
        XCTAssertEqual(r.requirements, ["Half stars."])
    }

    func testCopiedChatTextAddsARequirementAndOffersTheRework() async throws {
        let s = try session(checker: ["## Kind\nrequirement\n## New requirements\n- Support half stars.\n## Notes\nnone"])
        await s.addRequirement(from: "also support half stars please")
        XCTAssertEqual(s.task?.added, ["Support half stars."])
        XCTAssertEqual(s.task?.plan.understood.last, "Support half stars.")
        XCTAssertEqual(s.notice, "Requirements updated: 1 added.")
    }

    func testARequirementAlreadyInTheListIsNotAddedTwice() async throws {
        let s = try session(checker: ["## Kind\nrequirement\n## New requirements\n- Must-have: debounce requests by 300 ms.\n## Notes\nnone"])
        await s.addRequirement(from: "debounce by 300ms")
        XCTAssertEqual(s.task?.added, [])
        XCTAssertEqual(s.notice, "Nothing new in that text.")
    }

    func testReworkingReplacesTheStepsAfterTheCurrentOneAndWritesThemInTheBackground() async throws {
        let s = try session(lane: [Self.reply, TaskPlanTests.step2, TaskPlanTests.step3, TaskPlanTests.wrapUp])
        s.task?.added = ["Support half stars."]
        s.task?.plan.understood.append("Support half stars.")
        await s.reworkSteps()

        XCTAssertEqual(s.task?.plan.steps.map(\.title), ["Debounce hook", "Half-step helper", "Wire it in"])
        XCTAssertEqual(s.task?.edits, ["Step 1: let the hook take a number or a string."])
        XCTAssertEqual(s.task?.reworkSay, "Half steps change the value, so I will adjust the hook first.")
        XCTAssertEqual(s.task?.added, [])
        XCTAssertFalse(s.task?.reworking ?? true)
        XCTAssertEqual(s.task?.current, 1, "the candidate stays where they are")

        await s.stepRunner?.value
        let task = try XCTUnwrap(s.task)
        XCTAssertTrue((0..<task.pageCount).allSatisfy(task.isReady), "the new steps and the wrap-up were written")
        XCTAssertFalse(s.taskBusy)
        XCTAssertTrue(s.explanations.last?.question.hasPrefix("Rework:") ?? false)
    }

    func testReworkingStopsTheStepsStillBeingWrittenFirst() async throws {
        let s = try session(lane: [Self.reply, TaskPlanTests.step2, TaskPlanTests.step3, TaskPlanTests.wrapUp])
        s.task?.added = ["Support half stars."]
        var stopped = false
        s.stepRunner = Task { while !Task.isCancelled { try? await Task.sleep(nanoseconds: 5_000_000) }; stopped = true }
        await s.reworkSteps()
        XCTAssertTrue(stopped, "the old writer was cancelled and awaited")
        await s.stepRunner?.value
        XCTAssertFalse(s.taskBusy)
    }

    func testAnUnreadableReplyKeepsTheStepsAndTheRequirementsToTryAgain() async throws {
        let s = try session(lane: ["I am not sure what you mean."])
        s.task?.added = ["Support half stars."]
        await s.reworkSteps()
        XCTAssertEqual(s.task?.plan.steps.count, 3)
        XCTAssertEqual(s.task?.added, ["Support half stars."])
        XCTAssertFalse(s.task?.reworking ?? true)
        XCTAssertFalse(s.taskBusy)
        XCTAssertTrue(s.notice?.contains("Try again") ?? false)
    }

    func testEndingTheTaskWhileReworkingStartsNothingMore() async throws {
        let s = try session(lane: [Self.reply])
        s.task?.added = ["Support half stars."]
        let rework = Task { await s.reworkSteps() }
        await Task.yield()
        s.endTask()
        await rework.value
        XCTAssertNil(s.task)
        XCTAssertNil(s.stepRunner)
        XCTAssertFalse(s.taskBusy)
    }

    func testNotNowClearsTheOfferAndTheNextKeyPutsTheEditsCardAwayFirst() throws {
        let s = try session()
        s.task?.added = ["Support half stars."]
        s.dismissRework()
        XCTAssertEqual(s.task?.added, [])
        s.task?.edits = ["Step 1: change it."]
        s.nextStep()
        XCTAssertNil(s.task?.edits)
        XCTAssertEqual(s.task?.current, 1, "the first press only put the card away")
        s.task?.edits = []
        s.previousStep()
        XCTAssertNil(s.task?.edits)
        XCTAssertEqual(s.task?.current, 1)
    }
}

/// A requirement said aloud is only offered; nothing is added until the candidate accepts.
@MainActor
final class SpokenRequirementTests: XCTestCase {
    private func resultFile(_ text: String) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: ["type": "result", "is_error": false, "result": text])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sp-\(UUID().uuidString).json")
        try (json + Data("\n".utf8)).write(to: url)
        return url.path
    }

    private func session(_ replies: [String]) throws -> Session {
        let s = Session()
        s.task = TaskState(plan: TaskPlan.parse(TaskPlanTests.stage1), label: "Build it", sourceCard: UUID())
        let script = try replies.map { "read line; cat '\(try resultFile($0))'" }.joined(separator: "; ") + "; read line"
        s.lane = TaskLane(makeChecker: {
            ClaudeChat(executable: "/bin/sh", arguments: ["-c", script], cwd: NSTemporaryDirectory(),
                       environment: ProcessInfo.processInfo.environment, timeout: 5)
        })
        addTeardownBlock { @MainActor in s.lane.stop() }
        return s
    }

    func testOnlyARequirementIsRead() {
        XCTAssertEqual(SpokenRequirement.parse("## Kind\nrequirement\n## New requirement\nSupport half stars."), "Support half stars.")
        XCTAssertNil(SpokenRequirement.parse("## Kind\nother\n## New requirement\nnone"))
        XCTAssertNil(SpokenRequirement.parse("## Kind\nrequirement\n## New requirement\nnone"))
        XCTAssertNil(SpokenRequirement.parse("Sorry, I can't tell."))
        XCTAssertNil(SpokenRequirement.parse(nil))
    }

    func testARequirementSaidAloudIsOfferedNotAdded() async throws {
        let s = try session(["## Kind\nrequirement\n## New requirement\nClose the list on Escape."])
        await s.suggestRequirement(from: "oh and the list should close when you press escape")
        XCTAssertEqual(s.task?.suggested, "Close the list on Escape.")
        XCTAssertEqual(s.task?.added, [], "nothing is added until it is accepted")
        XCTAssertFalse(s.task?.plan.understood.contains("Close the list on Escape.") ?? true)
    }

    func testAQuestionOrChatterOffersNothing() async throws {
        let s = try session(["## Kind\nother\n## New requirement\nnone"])
        await s.suggestRequirement(from: "why did you choose useReducer here")
        XCTAssertNil(s.task?.suggested)
    }

    func testAcceptingAddsItAndTheOfferToRework() async throws {
        let s = try session(["## Kind\nrequirement\n## New requirement\nClose the list on Escape."])
        await s.suggestRequirement(from: "oh and the list should close on escape")
        s.acceptSuggestion()
        XCTAssertNil(s.task?.suggested)
        XCTAssertEqual(s.task?.added, ["Close the list on Escape."])
        XCTAssertEqual(s.task?.plan.understood.last, "Close the list on Escape.")
    }

    func testIgnoringOrWaitingRemovesTheOffer() async throws {
        let s = try session(["## Kind\nrequirement\n## New requirement\nClose the list on Escape.",
                             "## Kind\nrequirement\n## New requirement\nShow a loading state."])
        s.suggestionSeconds = 0.05
        await s.suggestRequirement(from: "oh and the list should close on escape")
        s.ignoreSuggestion()
        XCTAssertNil(s.task?.suggested)
        await s.suggestRequirement(from: "add a loading state while it fetches")
        XCTAssertNotNil(s.task?.suggested)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertNil(s.task?.suggested, "it fades away after a while")
    }

    func testARequirementAlreadyInTheListIsNotOffered() async throws {
        let s = try session(["## Kind\nrequirement\n## New requirement\nMust-have: debounce requests by 300 ms."])
        await s.suggestRequirement(from: "remember to debounce by three hundred milliseconds")
        XCTAssertNil(s.task?.suggested)
    }
}
