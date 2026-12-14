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
}
