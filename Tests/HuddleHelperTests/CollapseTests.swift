import XCTest
@testable import HuddleHelper

@MainActor
final class CollapseTests: XCTestCase {
    private func listening(after delay: Double = 0.05) -> Session {
        let s = Session()
        s.autoCollapse = true
        s.collapseAfter = delay
        s.running = true
        return s
    }

    private func pause(_ seconds: Double = 0.25) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    func testCollapsesWhenIdle() async {
        let s = listening()
        s.wake()
        await pause()
        XCTAssertTrue(s.collapsed)
    }

    func testTheIdleTimerNeverShrinksAColumnWhileATaskIsOpen() async {
        let s = listening()
        var plan = TaskPlan(); plan.steps = [TaskStep(title: "A")]
        s.task = TaskState(plan: plan, label: "x", sourceCard: UUID())
        s.wake()  // this arms the idle timer
        await pause()
        XCTAssertFalse(s.collapsed, "a task keeps the panel open, however long it is idle")
        s.task = nil
        s.wake()
        await pause()
        XCTAssertTrue(s.collapsed, "and the bar goes back to collapsing when the task is over")
    }

    func testStaysOpenWhileNotListening() async {
        let s = listening()
        s.running = false
        s.wake()
        await pause()
        XCTAssertFalse(s.collapsed)
    }

    func testSettingOffNeverCollapses() async {
        let s = listening()
        s.autoCollapse = false
        s.wake()
        await pause()
        XCTAssertFalse(s.collapsed)
    }

    func testWakeOpensACollapsedBar() async {
        let s = listening()
        s.collapse()
        XCTAssertTrue(s.collapsed)
        s.wake()
        XCTAssertFalse(s.collapsed)
    }

    func testPinnedAnswerKeepsItOpenUntilUnpinned() async {
        let s = listening()
        s.cards = [AnswerCard(time: Date(), question: "Q1")]
        s.togglePin()
        await pause()
        XCTAssertFalse(s.collapsed)
        s.togglePin()
        await pause()
        XCTAssertTrue(s.collapsed)
    }

    func testHoldOpenKeepsItOpenUntilReleased() async {
        let s = listening()
        s.holdOpen = true
        s.wake()
        await pause()
        XCTAssertFalse(s.collapsed)
        s.holdOpen = false
        await pause()
        XCTAssertTrue(s.collapsed)
    }

    func testPendingQuestionAndRunningAnswerKeepItOpen() async {
        let s = listening()
        s.pendingQuestion = "How would you"
        s.wake()
        await pause()
        XCTAssertFalse(s.collapsed)
    }

    func testManualCollapseWorksEvenWithAutoOff() {
        let s = listening()
        s.autoCollapse = false
        s.collapse()
        XCTAssertTrue(s.collapsed)
    }

    func testStopOpensTheBar() async {
        let s = listening()
        s.collapse()
        await s.stop()
        XCTAssertFalse(s.collapsed)
    }
}
