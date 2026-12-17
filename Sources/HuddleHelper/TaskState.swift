import Foundation

/// A build task being worked through, step by step, in the right-hand column.
struct TaskState: Equatable {
    var plan: TaskPlan
    var label: String
    var started = Date()
    var sourceCard: UUID  // the card that offered the task
    var current = 0
    var done: Set<Int> = []
    var failed: Set<Int> = []  // pages whose code could not be written; the last page is the wrap-up
    var interruption: UUID?  // a live answer shown over the task
    var lastCheck: CheckResult?  // the look at the editor that is shown over the task
    var checks: [CheckResult] = []
    var met: Set<Int> = []  // requirement numbers (from 1) the editor has been seen to meet
    var seenFiles: [String] = []  // files looked at, oldest first
    var wiring: [String]?  // nil: not checked; empty: the files fit together
    var screenNotes: [String] = []  // from screens added to the task
    var lookingAt: String?  // what a look in progress is doing
    var added: [String] = []  // requirements added since the steps were last reworked
    var reworking = false
    var suggested: String?  // a requirement the interviewer seems to have said aloud, offered to the candidate
    var edits: [String]?  // changes to steps already typed, shown over the task
    var reworkSay = ""

    /// The steps, then one last page with the checks and the talk track.
    var pageCount: Int { plan.steps.count + 1 }
    var onWrapUp: Bool { current == plan.steps.count }
    var isLast: Bool { current == pageCount - 1 }

    /// The page's content has arrived.
    func isReady(_ page: Int) -> Bool {
        page < plan.steps.count ? !plan.steps[page].code.isEmpty : !(plan.check.isEmpty && plan.talkTrack.isEmpty)
    }

    /// Marks the page done and goes to the next one; on the last page it only marks it done.
    mutating func advance() {
        done.insert(current)
        if current < pageCount - 1 { current += 1 }
    }

    mutating func back() { current = max(0, current - 1) }

    /// The editor already holds the work of steps 1 to `ahead`: those are marked done and the next one is shown.
    mutating func jumpAhead() {
        guard let a = lastCheck?.ahead else { return }
        let covered = min(max(a, 0), plan.steps.count)
        done.formUnion(0..<covered)
        current = covered  // the next step, or the wrap-up page
        lastCheck = nil
    }

    /// A check that says the code covers more than the step shown.
    var offersJump: Bool { (lastCheck?.ahead ?? 0) > current }
}
