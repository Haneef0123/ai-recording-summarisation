import XCTest
@testable import HuddleHelper

@MainActor
final class TaskStateTests: XCTestCase {
    private func state(steps: Int = 3) -> TaskState {
        var plan = TaskPlan()
        plan.steps = (1...steps).map { TaskStep(title: "Step \($0)") }
        return TaskState(plan: plan, label: "Build it", sourceCard: UUID())
    }

    func testDoneNextMarksThePageAndMovesOn() {
        var s = state()
        s.advance()
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.done, [0])
        s.advance(); s.advance()  // step 2, then the wrap-up page, and it stops there
        XCTAssertEqual(s.current, 3)
        XCTAssertTrue(s.onWrapUp && s.isLast)
        XCTAssertEqual(s.done, [0, 1, 2])
        s.advance()
        XCTAssertEqual(s.current, 3)
        XCTAssertEqual(s.done, [0, 1, 2, 3])
    }

    func testBackStopsAtTheFirstStep() {
        var s = state()
        s.advance(); s.back(); s.back()
        XCTAssertEqual(s.current, 0)
        XCTAssertEqual(s.done, [0], "going back does not undo a done step")
    }

    func testAPageIsReadyWhenItsContentHasArrived() {
        var s = state()
        XCTAssertFalse(s.isReady(0))
        s.plan.steps[0].code = "x"
        XCTAssertTrue(s.isReady(0))
        XCTAssertFalse(s.isReady(3))  // the wrap-up
        s.plan.check = ["a"]
        XCTAssertTrue(s.isReady(3))
    }

    func testAnAnswerAskedForDuringATaskIsPutAwayBeforeMovingOn() {
        let session = Session()
        session.task = state()
        let answer = UUID()
        session.task?.interruption = answer
        session.nextStep()
        XCTAssertNil(session.task?.interruption)
        XCTAssertEqual(session.task?.current, 0, "the first press only puts the answer away")
        session.nextStep()
        XCTAssertEqual(session.task?.current, 1)
        session.task?.interruption = answer
        session.previousStep()
        XCTAssertNil(session.task?.interruption)
        XCTAssertEqual(session.task?.current, 1)
    }

    func testTheShortcutsDoNothingWithoutATask() {
        let session = Session()
        session.nextStep(); session.previousStep(); session.putAwayInterruption()
        XCTAssertNil(session.task)
    }

    func testTheBarDoesNotCollapseOverATask() {
        let session = Session()
        session.running = true
        session.task = state()
        session.collapse()
        XCTAssertFalse(session.collapsed)
        session.task = nil
        session.collapse()
        XCTAssertTrue(session.collapsed)
    }

    func testTheColumnIsOnTheRightEdgeAtFullHeight() {
        let frame = AppDelegate.dockFrame(in: NSRect(x: 0, y: 24, width: 1440, height: 876))
        XCTAssertEqual(frame, NSRect(x: 1440 - 410 - 12, y: 36, width: 410, height: 852))
        XCTAssertGreaterThanOrEqual(AppDelegate.dockFrame(in: NSRect(x: 0, y: 0, width: 800, height: 300)).height, 400)
    }
}
