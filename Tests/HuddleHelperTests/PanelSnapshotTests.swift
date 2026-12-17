import AppKit
import SwiftUI
import XCTest
@testable import HuddleHelper

/// Renders the panel to PNGs (no screen recording needed). Skipped unless HH_SNAPSHOT_DIR is set.
final class PanelSnapshotTests: XCTestCase {
    private static let answer = """
        **Key points**
        - useMemo caches a value
        - useCallback caches a function
        - Use them when identity matters
        - Measure before adding either

        **Say it**
        useMemo caches a value; useCallback caches a function. I use useCallback when a handler goes to a memoized child. I measure before adding either, because memoizing has a cost.
        """

    @MainActor
    private func card(_ question: String, text: String = PanelSnapshotTests.answer, seconds: Double? = 2.1,
                      loading: Bool = false) -> AnswerCard {
        var card = AnswerCard(time: Date().addingTimeInterval(-4), question: question)
        card.text = text
        card.loading = loading
        card.seconds = seconds
        return card
    }

    @MainActor
    func testPanelSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["HH_SNAPSHOT_DIR"] else {
            throw XCTSkip("HH_SNAPSHOT_DIR not set")
        }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let transcript = FileManager.default.temporaryDirectory
            .appendingPathComponent("hh-snapshot-call-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: transcript) }
        try Self.transcriptText.write(to: transcript, atomically: true, encoding: .utf8)

        func session(running: Bool = true, hide: Bool = true) throws -> Session {
            let s = Session()
            s.hideFromShare = hide
            s.opacity = 1
            s.textScale = 1
            try s.load(transcriptFile: transcript.path)
            s.running = running
            return s
        }
        let earlier = [card("What does React.memo do?"), card("Explain how React reconciliation works."),
                       card("How would you decide when not to use them?")]
        let now = card("Tell me about the difference between useMemo and useCallback in React.")

        let idle = Session(); idle.hideFromShare = true
        let listening = try session(); listening.pendingQuestion = "How would you handle a large list in React"
        let answered = try session(); answered.cards = earlier + [now]
        let thinking = try session()
        thinking.cards = earlier + [card("How would you handle a large list?", text: "", seconds: nil, loading: true)]
        let newer = try session(); newer.cards = earlier + [now]; newer.select(earlier[2].id)
        let tray = try session(); tray.cards = earlier + [now]; tray.addToTray(Data([1])); tray.addToTray(Data([2]))
        let railOnly = try session(); railOnly.cards = earlier + [now]; railOnly.toggleCollapse()
        let railWaiting = try session(); railWaiting.cards = earlier; railWaiting.toggleCollapse(); railWaiting.cards = earlier + [now]
        for (name, session) in [("collapsed", railOnly), ("collapsed-answer-waiting", railWaiting)] {
            try render(session, appearance: .aqua, to: "\(dir)/\(name)-light.png", height: 300, width: 44)
            try render(session, appearance: .darkAqua, to: "\(dir)/\(name)-dark.png", height: 300, width: 44)
        }
        let working = try session()
        var workingCard = card("Plan \u{00B7} From 3 screenshots", text: "", seconds: nil, loading: true)
        workingCard.isPlan = true
        working.cards = earlier + [workingCard]
        let planStrip = try session()
        let buildCard = card("Build a search box that suggests results as you type.", text: "kind: build; size: large; confidence: high\n**Key points**\n- Debounce the input\n- Cancel stale requests\n- Arrow keys and Enter\n- Loading, empty, error\n**Say it**\nI would build a controlled input that waits 300 ms and shows results you can use from the keyboard.")
        planStrip.cards = [buildCard]
        planStrip.retain(buildCard.id, question: "Build a search box", images: [])
        let bullets = try session()
        bullets.cards = [card("What is the LTP?", text: "- The LTP streams from the websocket.\n- See src/core/services/LiveData/index.ts.")]
        let alarm = try session(hide: false); alarm.cards = [now]; alarm.notice = "Claude was slow, so this answer took the longer route."
        let coding = try session()
        coding.cards = earlier + [card("Write a debounce function.", text: """
            **Code**
            ```javascript
            function debounce(fn, delay = 300) {
              let timer;
              const debounced = (...args) => {
                clearTimeout(timer);
                timer = setTimeout(() => fn.apply(this, args), delay);
              };
              debounced.cancel = () => clearTimeout(timer);
              return debounced;
            }
            ```

            **Say it**
            I keep the timer in a closure. Every call clears the old timer and starts a new one, so the function runs once typing stops. I also return a cancel method so a React component can clear it on unmount.
            """)]
        let failed = try session(); failed.cards = [card("Explain closures.", text: "Claude failed: not logged in", seconds: nil)]

        let states: [(String, Session)] = [("idle", idle), ("hearing", listening), ("answered", answered),
                                           ("thinking", thinking), ("new-waiting", newer), ("bullets", bullets), ("plan-strip", planStrip), ("task-working", working), ("tray", tray),
                                           ("alarm-and-notice", alarm), ("failed", failed), ("code", coding)]
        for (name, session) in states {
            try render(session, appearance: .aqua, to: "\(dir)/\(name)-light.png")
            try render(session, appearance: .darkAqua, to: "\(dir)/\(name)-dark.png")
        }
        // the second sentence of the script is the current one
        answered.setLine(1)
        try render(answered, appearance: .darkAqua, to: "\(dir)/answered-line2-dark.png")
        answered.setLine(0)
        // see-through and large text, dark
        answered.opacity = 0.6; answered.textScale = 1.3
        try render(answered, appearance: .darkAqua, to: "\(dir)/answered-dark-see-through-large.png")
    }

    /// The right-hand column in its states.
    @MainActor
    func testTaskViewSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["HH_SNAPSHOT_DIR"] else { throw XCTSkip("HH_SNAPSHOT_DIR not set") }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        func task(current: Int, code upTo: Int, failed: Set<Int> = []) -> Session {
            let s = Session()
            s.opacity = 1; s.textScale = 1; s.hideFromShare = true
            var plan = TaskPlan.parse(TaskPlanTests.stage1)
            let codes = [TaskPlanTests.step1, TaskPlanTests.step2, TaskPlanTests.step3]
            for i in 0..<min(upTo, 3) { plan.applyStep(i, codes[i]) }
            if upTo > 3 { plan.applyWrapUp(TaskPlanTests.wrapUp) }
            var state = TaskState(plan: plan, label: "Build a search box with autocomplete", sourceCard: UUID())
            state.started = Date().addingTimeInterval(-14 * 60)
            state.current = current
            state.done = Set(0..<current)
            state.failed = failed
            s.task = state
            return s
        }
        let writing = task(current: 2, code: 2)
        let failed = task(current: 1, code: 1, failed: [1])
        let wrap = task(current: 3, code: 4)
        let interrupted = task(current: 1, code: 3)
        var answer = card("What if there are 10,000 items?", text: "kind: concept; size: small; confidence: high\n**Key points**\n- Render only the visible rows\n- Keep the filter off the main thread\n**Say it**\nI would render only the rows on screen, a windowed list, and keep the filter off the main thread if it gets slow.")
        interrupted.cards = [answer]
        interrupted.task?.interruption = answer.id
        let waiting = task(current: 1, code: 3)
        answer.loading = true; answer.text = ""
        waiting.cards = [answer]
        waiting.task?.interruption = answer.id
        let checked = task(current: 0, code: 3)
        checked.task?.lastCheck = CheckResult.parse(CheckResultTests.reply, step: 0)
        checked.task?.met = [1, 2]
        checked.task?.seenFiles = ["src/StarRating.tsx", "src/App.tsx"]
        checked.task?.wiring = ["App imports { StarRating } but it is a default export."]
        checked.notice = "Requirements updated: 1 added."
        let looking = task(current: 1, code: 3)
        looking.task?.lookingAt = "Checking your code"
        let offer = task(current: 1, code: 3)
        offer.task?.added = ["Support half stars: clicking the left half of a star gives x.5."]
        let reworked = task(current: 1, code: 3)
        reworked.task?.edits = ["Step 1: let the value be a number with halves.", "Step 2: change the radio buttons to a slider."]
        reworked.task?.reworkSay = "Half stars do not fit radio buttons, so I will make the widget one slider."
        let suggested = task(current: 1, code: 3)
        suggested.task?.suggested = "Close the list when Escape is pressed."
        let reworking = task(current: 1, code: 3)
        reworking.task?.reworking = true
        for (name, session) in [("task-rework-offer", offer), ("task-rework-edits", reworked), ("task-reworking", reworking), ("task-suggested", suggested)] {
            try render(session, appearance: .aqua, to: "\(dir)/\(name)-light.png", height: 860, width: 454)
            try render(session, appearance: .darkAqua, to: "\(dir)/\(name)-dark.png", height: 860, width: 454)
        }
        for (name, session) in [("task-checked", checked), ("task-looking", looking)] {
            try render(session, appearance: .aqua, to: "\(dir)/\(name)-light.png", height: 980, width: 454)
            try render(session, appearance: .darkAqua, to: "\(dir)/\(name)-dark.png", height: 980, width: 454)
        }
        for (name, session) in [("task-step", task(current: 1, code: 3)), ("task-writing", writing), ("task-failed", failed),
                                ("task-wrap", wrap), ("task-interruption", interrupted), ("task-asking", waiting)] {
            try render(session, appearance: .aqua, to: "\(dir)/\(name)-light.png", height: 860, width: 454)
            try render(session, appearance: .darkAqua, to: "\(dir)/\(name)-dark.png", height: 860, width: 454)
        }
    }

    @MainActor
    private func render(_ session: Session, appearance: NSAppearance.Name, to path: String, height: CGFloat = 340, width: CGFloat = 1000) throws {
        let view = NSHostingView(rootView: PanelView(session: session))
        view.frame = NSRect(x: 0, y: 0, width: width, height: height)
        view.appearance = NSAppearance(named: appearance)

        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()

        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw XCTSkip("bitmapImageRepForCachingDisplay returned nil for \(path)")
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw XCTSkip("PNG representation failed for \(path)")
        }
        try data.write(to: URL(fileURLWithPath: path))
    }

    private static let transcriptText = """
        Them: so we need to look at how the memo hooks behave
        Me: sure, go ahead
        Them: tell me about the difference between use memo and use callback in React
        Them: and how would you handle that with a large list
        """
}
