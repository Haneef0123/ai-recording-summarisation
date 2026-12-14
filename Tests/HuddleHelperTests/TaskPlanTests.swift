import XCTest
@testable import HuddleHelper

final class TaskPlanTests: XCTestCase {
    static let stage1 = """
        ## Understood
        1. Must-have: a search box that shows suggestions as the user types.
        2. Must-have: debounce requests by 300 ms.
        3. Nice to have: cache results by query.

        ## Unclear
        - What api.ts exports.
        - Whether arrow keys wrap.

        ## Ask the interviewer
        1. Can I change `api.ts`?
        2. Should an empty input close the list?

        ## Approach
        - A debounce hook and a fetch hook.
        - Abort stale requests.

        ## Files
        src/hooks/useDebounce.ts | new | debounce a value
        src/App.tsx | edit | render the component

        ## Steps
        1. Debounce hook | src/hooks/useDebounce.ts | whole file
        2. Component | src/components/Autocomplete.tsx | input and list
        3. Wire into app | src/App.tsx | render it

        ## Say first
        "So I'll build a search box with a 300 ms debounce. Can I change api.ts? And should an empty input close the list?"
        """

    static let stage2 = """
        ### 1. Debounce hook
        path: src/hooks/useDebounce.ts
        ```tsx
        export function useDebounce<T>(value: T, ms: number) {
          // ## not a heading, this is code
          return value;
        }
        ```
        Say: "The timer is cleared on every change."

        ### 2. Component
        path: src/components/Autocomplete.tsx
        ```tsx
        export function Autocomplete() { return null; }
        ```
        Say: "One component owns the input and the list."

        ### 4. A step the plan did not list
        path: src/extra.ts
        ```tsx
        export const x = 1;
        ```

        ## Check
        - Type ap fast, see one request.
        - Press Escape, the list closes.

        ## Talk track
        - "I'll split this into a hook and a component."
        - "Focus never leaves the input."
        """

    func testStageOneIsReadSectionByHeading() {
        let plan = TaskPlan.parse(Self.stage1)
        XCTAssertEqual(plan.understood.count, 3)
        XCTAssertEqual(plan.unclear, ["What api.ts exports.", "Whether arrow keys wrap."])
        XCTAssertEqual(plan.questions, ["Can I change `api.ts`?", "Should an empty input close the list?"])
        XCTAssertEqual(plan.approach.count, 2)
        XCTAssertEqual(plan.files, [TaskFile(path: "src/hooks/useDebounce.ts", kind: "new", purpose: "debounce a value"),
                                    TaskFile(path: "src/App.tsx", kind: "edit", purpose: "render the component")])
        XCTAssertEqual(plan.steps.map(\.title), ["Debounce hook", "Component", "Wire into app"])  // the numbers are gone
        XCTAssertEqual(plan.steps[1].path, "src/components/Autocomplete.tsx")
        XCTAssertEqual(plan.steps[1].place, "input and list")
        XCTAssertEqual(plan.sayFirst.count, 3)
        XCTAssertFalse(plan.sayFirst[0].hasPrefix("\""))
        XCTAssertFalse(plan.hasSolution)
    }

    func testNoneUnderUnclearMeansNothingUnclear() {
        XCTAssertEqual(TaskPlan.parse("## Unclear\nnone\n\n## Steps\n1. A | a.ts | x").unclear, [])
    }

    func testTheSolutionFillsTheStepsByNumber() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applySolution(Self.stage2)
        XCTAssertTrue(plan.hasSolution)
        XCTAssertTrue(plan.steps[0].code.contains("useDebounce<T>"))
        XCTAssertTrue(plan.steps[0].code.contains("## not a heading"))  // a heading inside a fence is code
        XCTAssertEqual(plan.steps[0].say, "The timer is cleared on every change.")
        XCTAssertEqual(plan.steps[1].path, "src/components/Autocomplete.tsx")
        XCTAssertEqual(plan.steps[2].code, "")  // the plan's third step got no code
        XCTAssertEqual(plan.steps.count, 4)  // a step the plan did not list is added
        XCTAssertEqual(plan.steps[3].path, "src/extra.ts")
        XCTAssertEqual(plan.check.count, 2)
        XCTAssertEqual(plan.talkTrack, ["I'll split this into a hook and a component.", "Focus never leaves the input."])
    }

    func testThePlanShowsAsKeyPointsAndAScript() {
        var plan = TaskPlan.parse(Self.stage1)
        let parts = AnswerParts.parse(plan.planCardText)
        XCTAssertEqual(parts.keyPoints.first, "Debounce hook (src/hooks/useDebounce.ts)")
        XCTAssertTrue(parts.keyPoints.contains("Unclear: What api.ts exports."))
        XCTAssertEqual(parts.script.count, 3)
        // more than seven steps are summarised
        plan.steps = (1...10).map { TaskStep(title: "Step \($0)") }
        XCTAssertTrue(AnswerParts.parse(plan.planCardText).keyPoints.contains("and 3 more steps"))
        plan.steps = (1...8).map { TaskStep(title: "Step \($0)") }
        XCTAssertTrue(AnswerParts.parse(plan.planCardText).keyPoints.contains("and 1 more step"))
    }

    func testTheSolutionShowsAsOneCodeBlockAndATalkTrack() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applySolution(Self.stage2)
        let parts = AnswerParts.parse(plan.solutionCardText)
        XCTAssertTrue(parts.code?.contains("// 1. Debounce hook · src/hooks/useDebounce.ts") == true)
        XCTAssertTrue(parts.code?.contains("export const x = 1;") == true)
        XCTAssertEqual(parts.script.count, 2)
    }

    func testTheNotesGetHeadingsTwoLevelsDownExceptInCode() {
        let notes = TaskPlan.forNotes(Self.stage1 + "\n" + Self.stage2)
        XCTAssertTrue(notes.contains("#### Understood"))
        XCTAssertTrue(notes.contains("##### 1. Debounce hook"))
        XCTAssertTrue(notes.contains("#### Talk track"))
        XCTAssertFalse(notes.contains("\n## "))
        XCTAssertTrue(notes.contains("          // ## not a heading, this is code") || notes.contains("// ## not a heading, this is code"))  // code is untouched
    }

    func testTheLaneHasFiveMinutesForEachQuestion() {
        XCTAssertEqual(Claude.taskTimeout, 300)
    }

    func testAnUnreadableReplyIsShownAsItWas() {
        let odd = "I could not do that.\nSorry."
        XCTAssertEqual(TaskPlan.parse(odd).planCardText, odd)
        var plan = TaskPlan()
        plan.applySolution(odd)
        XCTAssertEqual(plan.solutionCardText, odd)
    }
}
