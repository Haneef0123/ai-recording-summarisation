import XCTest
@testable import HuddleHelper

final class CheckResultTests: XCTestCase {
    static let reply = """
        ## File
        src/StarRating.tsx
        ## Done
        - Props are typed.
        - Stars render from max.
        ## Differs
        - You used a for loop where the plan used map. Same result.
        ## Missing
        - No aria-label on the stars.
        ## Fix
        ```tsx
        <button aria-label={`${i} stars`}>
        ```
        ## Requirements met
        1, 2
        ## Ahead
        2
        """

    func testAReplyIsReadSectionByHeading() {
        let r = CheckResult.parse(Self.reply, step: 1)
        XCTAssertEqual(r.file, "src/StarRating.tsx")
        XCTAssertEqual(r.step, 1)
        XCTAssertEqual(r.done, ["Props are typed.", "Stars render from max."])
        XCTAssertEqual(r.differs.count, 1)
        XCTAssertEqual(r.missing, ["No aria-label on the stars."])
        XCTAssertEqual(r.fix, "<button aria-label={`${i} stars`}>")
        XCTAssertEqual(r.met, [1, 2])
        XCTAssertEqual(r.ahead, 2)
        XCTAssertFalse(r.isClean)
    }

    func testNoneMeansNothingAndUnknownMeansNoFile() {
        let r = CheckResult.parse("## File\nunknown\n## Done\n- Good.\n## Differs\nnone\n## Missing\nnone\n## Fix\nnone\n## Requirements met\nnone\n## Ahead\nnone", step: 0)
        XCTAssertEqual(r.file, "")
        XCTAssertEqual(r.differs, [])
        XCTAssertEqual(r.missing, [])
        XCTAssertEqual(r.fix, "")
        XCTAssertEqual(r.met, [])
        XCTAssertNil(r.ahead)
        XCTAssertTrue(r.isClean)
    }

    func testAReplyWithNoSectionsReadsAsEmpty() {
        let r = CheckResult.parse("I can't see any code.", step: 3)
        XCTAssertEqual(r, CheckResult(step: 3, time: r.time))
    }

    func testAScreenAddsRequirementsAndNotes() {
        let a = AddedScreen.parse("## New requirements\n- The rating must support half stars.\n- Max is 10.\n## Notes\n- An error says value is undefined.")
        XCTAssertEqual(a.requirements, ["The rating must support half stars.", "Max is 10."])
        XCTAssertEqual(a.notes, ["An error says value is undefined."])
        XCTAssertEqual(AddedScreen.parse("## New requirements\nnone\n## Notes\nnone"), AddedScreen())
    }

    func testTheJumpMarksTheStepsDoneAndShowsTheNext() {
        var plan = TaskPlan(); plan.steps = (1...5).map { TaskStep(title: "S\($0)") }
        var s = TaskState(plan: plan, label: "x", sourceCard: UUID())
        s.lastCheck = CheckResult.parse("## Ahead\n3", step: 0)
        XCTAssertTrue(s.offersJump)
        s.jumpAhead()
        XCTAssertEqual(s.done, [0, 1, 2])
        XCTAssertEqual(s.current, 3)
        XCTAssertNil(s.lastCheck)
        // covering every step goes to the wrap-up page
        s.lastCheck = CheckResult.parse("## Ahead\n9", step: 3)
        s.jumpAhead()
        XCTAssertEqual(s.current, 5)
        XCTAssertTrue(s.onWrapUp)
        // no jump when the code only covers the step shown
        s.current = 2
        s.lastCheck = CheckResult.parse("## Ahead\n2", step: 2)
        XCTAssertFalse(s.offersJump)
    }
}
