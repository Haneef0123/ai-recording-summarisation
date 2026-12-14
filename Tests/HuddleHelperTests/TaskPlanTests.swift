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

    static let step1 = """
        ### 1. Debounce hook
        path: src/hooks/useDebounce.ts
        ```tsx
        export function useDebounce<T>(value: T, ms: number) {
          // ## not a heading, this is code
          return value;
        }
        ```
        Say: "The timer is cleared on every change."
        """
    static let step2 = "path: src/components/Autocomplete.tsx\n```tsx\nexport function Autocomplete() { return null; }\n```\nSay: One component owns the input and the list."
    static let step3 = "### 3. Wire into app\npath: src/App.tsx\n```tsx\nexport default function App() { return <Autocomplete />; }\n```\nSay: \"It is mounted once.\""
    static let wrapUp = """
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

    func testOneStepFillsItsCodePathAndSayLine() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applyStep(0, Self.step1)
        XCTAssertTrue(plan.hasSolution)
        XCTAssertTrue(plan.steps[0].code.contains("useDebounce<T>"))
        XCTAssertTrue(plan.steps[0].code.contains("## not a heading"))  // a heading inside a fence is code
        XCTAssertEqual(plan.steps[0].say, "The timer is cleared on every change.")
        XCTAssertEqual(plan.steps[1].code, "")  // the others are untouched
    }

    func testAStepWithoutItsHeadingOrWithAnotherNumberStillGoesToTheStepAskedFor() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applyStep(1, Self.step2)
        XCTAssertEqual(plan.steps[1].path, "src/components/Autocomplete.tsx")
        XCTAssertEqual(plan.steps[1].say, "One component owns the input and the list.")
        plan.applyStep(2, Self.step3.replacingOccurrences(of: "### 3.", with: "### 9."))
        XCTAssertTrue(plan.steps[2].code.contains("<Autocomplete />"))
        XCTAssertEqual(plan.steps.count, 3)  // no step was added
        plan.applyStep(7, Self.step1)  // out of range is ignored
        XCTAssertEqual(plan.steps.count, 3)
    }

    func testTheWrapUpGivesTheChecksAndTheTalkTrack() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applyWrapUp(Self.wrapUp)
        XCTAssertEqual(plan.check.count, 2)
        XCTAssertEqual(plan.talkTrack, ["I'll split this into a hook and a component.", "Focus never leaves the input."])
    }

    func testAFreshProcessIsGivenTheStepsWrittenBeforeTheOneAskedFor() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applyStep(0, Self.step1)
        plan.applyStep(1, Self.step2)
        XCTAssertEqual(plan.written(before: 0), [])
        XCTAssertEqual(plan.written(before: 2).count, 2)
        XCTAssertTrue(plan.written(before: 2)[0].hasPrefix("### 1. Debounce hook\npath: src/hooks/useDebounce.ts"))
    }

    func testTheFinishedSolutionForTheNotesHasEveryWrittenStepAndTheEnding() {
        var plan = TaskPlan.parse(Self.stage1)
        plan.applyStep(0, Self.step1)
        plan.applyStep(2, Self.step3)
        plan.applyWrapUp(Self.wrapUp)
        let notes = plan.solutionForNotes
        XCTAssertTrue(notes.contains("##### 1. Debounce hook"))
        XCTAssertFalse(notes.contains("##### 2."), "a step that was never written is left out")
        XCTAssertTrue(notes.contains("##### 3. Wire into app"))
        XCTAssertTrue(notes.contains("#### Check"))
        XCTAssertTrue(notes.contains("#### Talk track"))
        XCTAssertFalse(notes.contains("\n## "))
    }

    func testTheNotesGetHeadingsTwoLevelsDownExceptInCode() {
        let notes = TaskPlan.forNotes(Self.stage1 + "\n" + Self.step1 + "\n" + Self.wrapUp)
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
        plan.applyStep(0, odd)
        XCTAssertFalse(plan.hasSolution)
    }
}
