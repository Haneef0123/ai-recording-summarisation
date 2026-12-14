import AppKit
import Foundation
import Observation

enum Speaker: String { case them = "Them", me = "Me" }

struct Line: Identifiable {
    let id = UUID()
    let start: Date
    let speaker: Speaker
    let text: String
}

struct Explanation {
    let time: Date
    let question: String
    let answer: String
}

/// How the panel is drawn: follow macOS, or force light or dark.
enum Look: String, CaseIterable { case system = "System", light = "Light", dark = "Dark" }

/// The transcript, plus the capture -> whisper pipeline that fills it.
@MainActor @Observable
final class Session {
    private(set) var lines: [Line] = []
    var running = false  // relaxed for the snapshot test (state b)
    private(set) var explanations: [Explanation] = []
    var answer = ""  // latest explanation, shown in the panel; relaxed for the snapshot test
    private(set) var explaining = false
    private(set) var summarizing = false
    var notesURL: URL?  // relaxed for the snapshot test (state c)
    var question = ""  // lives here so the global shortcut can read it
    var answerTitle = "Explanation"  // "He asked: ..." for an auto answer
    var autoAnswer = true  // answer his questions without a button press
    var muted = false  // drops what the mic hears (Me); the call audio (Them) carries on
    var cards: [AnswerCard] = []  // the last 10 answers, oldest first; relaxed for tests
    var viewingID: UUID? {  // nil follows the newest answer; set when you pin or pick an older one
        didSet { wake() }  // pinning or picking an answer is activity, and a pinned answer keeps the bar open
    }
    var notice: String?  // a warning for the banner, for example a slow answer
    var pendingQuestion = ""  // lines of a question still being heard, before the answer starts
    private(set) var chatReady = false
    var look = Session.initialLook() {
        didSet { UserDefaults.standard.set(look.rawValue, forKey: "look") }
    }
    /// Dark is the default. The first run of this version also moves an earlier saved Look to Dark.
    static func initialLook(_ defaults: UserDefaults = .standard) -> Look {
        if !defaults.bool(forKey: "lookDarkDefault") {
            defaults.set(true, forKey: "lookDarkDefault")
            defaults.set(Look.dark.rawValue, forKey: "look")
        }
        return Look(rawValue: defaults.string(forKey: "look") ?? "") ?? .dark
    }
    /// How solid the panel background is, 0.4 to 1; the text is always solid.
    var opacity = (UserDefaults.standard.object(forKey: "opacity") as? Double) ?? 0.94 {
        didSet { UserDefaults.standard.set(opacity, forKey: "opacity") }
    }
    var textScale = (UserDefaults.standard.object(forKey: "textScale") as? Double) ?? 1.0 {
        didSet { UserDefaults.standard.set(textScale, forKey: "textScale") }
    }

    // MARK: Auto-collapse
    /// While listening, the bar shrinks to a thin strip once nothing has happened for `collapseAfter` seconds.
    var autoCollapse = (UserDefaults.standard.object(forKey: "autoCollapse") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoCollapse, forKey: "autoCollapse"); wake() }
    }
    var collapseAfter = (UserDefaults.standard.object(forKey: "collapseAfter") as? Double) ?? 20 {
        didSet { UserDefaults.standard.set(collapseAfter, forKey: "collapseAfter"); wake() }
    }
    private(set) var collapsed = false
    /// Set by the panel while the pointer is over it, a popover is open or the Ask field has focus.
    var holdOpen = false {
        didSet { if oldValue && !holdOpen { restartCollapseTimer() } }
    }
    @ObservationIgnored private var collapseTask: Task<Void, Never>?

    /// Expands the bar and restarts the idle timer. `extra` keeps it open longer, for example while an answer is read out.
    func wake(extra: Double = 0) {
        collapsed = false
        restartCollapseTimer(extra: extra)
    }

    func collapse() { if running, task == nil { collapsed = true } }

    private func restartCollapseTimer(extra: Double = 0) {
        collapseTask?.cancel()
        guard running, autoCollapse, !collapsed else { return }
        collapseTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64((collapseAfter + extra) * 1_000_000_000))
            guard !Task.isCancelled, !holdOpen, viewingID == nil, pendingQuestion.isEmpty, !explaining, task == nil else { return }
            collapsed = true
        }
    }

    /// The card on screen: the one you picked or pinned, else the newest.
    var shown: AnswerCard? { cards.first { $0.id == viewingID } ?? cards.last }
    /// A newer answer that is waiting while you look at an older or pinned one.
    var newerWaiting: AnswerCard? {
        guard viewingID != nil, let last = cards.last, last.id != shown?.id else { return nil }
        return last
    }

    private var lineState: (card: UUID, index: Int)?
    /// The script sentence you are on (0-based); each answer starts at its first sentence.
    var currentLine: Int { lineState?.card == shown?.id ? (lineState?.index ?? 0) : 0 }
    func setLine(_ index: Int) { if let id = shown?.id { lineState = (id, max(index, 0)) } }
    func stepLine(_ delta: Int, of count: Int) {
        guard count > 0 else { return }
        setLine(min(max(currentLine + delta, 0), count - 1))
    }

    func select(_ id: UUID) { viewingID = id == cards.last?.id ? nil : id }
    func jumpToLatest() { viewingID = nil }
    func togglePin() { viewingID = viewingID == nil ? cards.last?.id : nil }
    /// +1 goes to an older answer, -1 to a newer one.
    func step(_ older: Int) {
        guard let current = cards.firstIndex(where: { $0.id == shown?.id }) else { return }
        let target = min(max(current - older, 0), cards.count - 1)
        select(cards[target].id)
    }
    func bumpText(_ delta: Double) { textScale = min(1.6, max(0.8, ((textScale + delta) * 10).rounded() / 10)) }
    // keeps the panel out of screen shares and recordings; you still see it
    var hideFromShare = (UserDefaults.standard.object(forKey: "hideFromShare") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(hideFromShare, forKey: "hideFromShare") }
    }
    // lets answers draw on the notes about your own repos; off sends Claude nothing about them
    var useRepoKnowledge = (UserDefaults.standard.object(forKey: "useRepoKnowledge") as? Bool) ?? true {
        didSet {
            UserDefaults.standard.set(useRepoKnowledge, forKey: "useRepoKnowledge")
            chat?.stop()  // the notes are part of the process's instructions, so the next question starts a new one
            chat = nil
            chatReady = false
            if running { Task { await ensureChat()?.warmUp() } }
        }
    }
    private var knowledge: String? { useRepoKnowledge ? RepoKnowledge.prompt() : nil }
    @ObservationIgnored private var lastQA: (time: Date, q: String, a: String)?
    @ObservationIgnored private var chat: ClaudeChat?  // one Claude process for the whole call
    @ObservationIgnored private var sent: Set<UUID> = []  // lines the chat has already been given
    @ObservationIgnored private var asked: [String] = []  // question lines waiting for him to stop talking
    @ObservationIgnored private var askTask: Task<Void, Never>?
    @ObservationIgnored private var askedSince = Date()
    @ObservationIgnored private var lastAuto = Date.distantPast
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored var onLine: ((Line) -> Void)?
    @ObservationIgnored private let whisper = Whisper()
    @ObservationIgnored private var capture: AudioCapture?
    @ObservationIgnored private var inflight: [Task<Void, Never>] = []

    func start() async {
        guard !running else { return }
        running = true
        muted = false
        (lines, explanations, answer, notesURL, startedAt) = ([], [], "", nil, Date())
        (asked, lastAuto, answerTitle) = ([], .distantPast, "Explanation")
        (cards, viewingID, notice, pendingQuestion) = ([], nil, nil, "")
        lastQA = nil
        sent = []
        wake()
        Task { await ensureChat()?.warmUp() }  // pays the cold start before the first question
        do { try await whisper.start() } catch {
            fputs("whisper-server failed: \(error)\n", stderr)
            running = false
            return
        }
        capture = AudioCapture { [weak self] speaker, chunk in
            Task { @MainActor in self?.transcribe(speaker, chunk) }
        }
        await capture?.start()
    }

    func stop() async {
        guard running else { return }
        muted = false
        askTask?.cancel()  // no auto answer after Stop
        pendingQuestion = ""
        clearTray()
        retained = [:]
        endTask()
        lane.stop()
        chat?.stop()
        chat = nil
        chatReady = false
        collapseTask?.cancel()
        collapsed = false  // the notes link and Start button need the full bar
        capture?.stop()  // flushes the last partial chunks into inflight
        capture = nil
        await Task.yield()
        for t in inflight { await t.value }
        inflight = []
        whisper.stop()
        running = false
    }

    func toggle() async {
        if running { await stop(); await finish() } else { await start() }
    }

    /// Headless test input: `Them: ...` / `Me: ...` lines, one second apart from now.
    func load(transcriptFile path: String) throws {
        startedAt = Date()
        let rows = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
        lines = rows.enumerated().compactMap { i, row in
            let parts = row.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let who = Speaker(rawValue: String(parts[0])) else { return nil }
            return Line(start: startedAt.addingTimeInterval(Double(i)), speaker: who,
                        text: parts[1].trimmingCharacters(in: .whitespaces))
        }
    }

    /// What was copied, as a question: trimmed, cut at 4000 characters, nil when empty.
    static func clipboardQuestion(_ raw: String?) -> String? {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : String(text.prefix(4000))
    }

    /// Answers the text on the clipboard like a spoken question, for one copied from the call's chat.
    func askFromClipboard() async {
        guard let q = Session.clipboardQuestion(NSPasteboard.general.string(forType: .string)) else {
            notice = "Nothing copied. Select the question in the chat, press \u{2318}C, then try again."
            return
        }
        if task != nil { await addRequirement(from: q) } else { await explain(heard: q) }
    }

    /// Screens waiting to be answered together, for a task that is longer than one screen. Memory only.
    static let trayLimit = 6
    private(set) var tray: [Data] = []
    @ObservationIgnored private var trayTimer: Task<Void, Never>?

    /// False when the tray is full. The tray empties itself after 2 minutes.
    @discardableResult func addToTray(_ png: Data) -> Bool {
        guard tray.count < Session.trayLimit else { return false }
        tray.append(png)
        trayTimer?.cancel()
        trayTimer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120 * 1_000_000_000)
            if !Task.isCancelled { tray = [] }
        }
        return true
    }

    func clearTray() {
        trayTimer?.cancel()
        tray = []
    }

    /// Reads the front window (a question or task on a page or in the chat). `add` only puts the screen in the
    /// tray; otherwise the tray and this screen are answered together. Pictures go to Claude and are not kept.
    func askFromScreen(add: Bool = false) async {
        if task != nil {  // during a task the same keys look at your editor
            if add { await addToTask() } else { await checkMyCode() }
            return
        }
        guard add || !explaining else { return }
        do {
            let png = try await grabWindow()
            if add {
                if addToTray(png) { wake() } else { notice = "The tray is full (\(Session.trayLimit) screens). Press the camera button to answer them." }
            } else {
                let shots = tray + [png]
                clearTray()
                await explain(images: shots)
            }
        } catch { notice = error.localizedDescription }
    }

    /// What a card was asked, kept in memory for 10 minutes so a build plan can use it again. Screens are never saved.
    struct Retained { let question: String; let images: [Data]; let time: Date }
    static let retainFor: TimeInterval = 600
    @ObservationIgnored private(set) var retained: [UUID: Retained] = [:]

    func retain(_ id: UUID, question: String, images: [Data], at time: Date = Date()) {
        retained[id] = Retained(question: question, images: images, time: time)
        for (old, _) in retained.sorted(by: { $0.value.time > $1.value.time }).dropFirst(3) { retained[old] = nil }
    }

    func isRetained(_ id: UUID, now: Date = Date()) -> Bool {
        retained[id].map { now.timeIntervalSince($0.time) < Session.retainFor } ?? false
    }

    /// The card looks like a build task big enough for a plan, and nothing has been asked of it yet.
    func offersPlan(_ card: AnswerCard, now: Date = Date()) -> Bool {
        !card.loading && !card.isPlan && !card.planDismissed && card.parts.suggestsPlan && isRetained(card.id, now: now)
    }

    func dismissPlan(_ id: UUID) {
        if let i = cards.firstIndex(where: { $0.id == id }) { cards[i].planDismissed = true }
    }

    /// The task lane: its own Claude process, so spoken questions are still answered while a task is worked out.
    @ObservationIgnored var lane = TaskLane()
    private(set) var taskBusy = false  // the lane is planning or writing
    var task: TaskState?  // set while a build task is being worked through; relaxed for tests
    @ObservationIgnored var stepRunner: Task<Void, Never>?

    /// Plans the build task of the card shown (or else the newest card that offers one), about 20 s, then opens the
    /// task in the column and writes its steps one after another in the background. If the plan fails, the strip comes back.
    func startLiveCoding() async {
        guard !taskBusy, task == nil else { notice = "A task is already being worked on."; return }
        guard let card = [shown].compactMap({ $0 }).filter({ offersPlan($0) }).first ?? cards.last(where: { offersPlan($0) }),
              let source = retained[card.id] else {
            notice = "No build task to start. Ask about it first, or capture the screens again."
            return
        }
        dismissPlan(card.id)
        taskBusy = true
        let label = source.images.isEmpty ? String(source.question.prefix(60))
            : source.images.count == 1 ? "From screenshot" : "From \(source.images.count) screenshots"
        let planID = addTaskCard("Plan \u{00B7} \(label)")
        do {
            let raw = try await lane.plan(task: source.images.isEmpty ? source.question : nil, images: source.images)
            let plan = TaskPlan.parse(raw)
            finishTaskCard(planID, text: plan.planCardText)
            explanations.append(Explanation(time: Date(), question: "Plan: \(label)", answer: TaskPlan.forNotes(raw)))
            guard !plan.steps.isEmpty else { taskBusy = false; return }  // nothing to walk through: the plan card is all there is
            task = TaskState(plan: plan, label: label, sourceCard: card.id)
            wake()
            stepRunner = Task { await writeSteps() }
        } catch {
            finishTaskCard(planID, text: "Claude failed: \(error.localizedDescription)")
            dismissPlanUndo(card.id)
            taskBusy = false
        }
    }

    private func dismissPlanUndo(_ id: UUID) {
        if let i = cards.firstIndex(where: { $0.id == id }) { cards[i].planDismissed = false }  // the strip comes back
    }

    /// Every step in order, then the checks and the talk track. The first is ready in seconds; the rest are written while
    /// the candidate works.
    private func writeSteps(from start: Int = 0) async {
        defer { taskBusy = false }
        guard let total = task?.plan.steps.count else { return }
        for i in min(start, total)..<total {
            guard task != nil, !Task.isCancelled else { return }
            await writeStep(i)
        }
        guard task != nil, !Task.isCancelled else { return }
        await writeWrapUp()
    }

    private func writeStep(_ i: Int) async {
        guard let plan = task?.plan, plan.steps.indices.contains(i) else { return }
        let step = plan.steps[i]
        task?.failed.remove(i)
        do {
            let text = try await lane.solveStep(i + 1, of: plan.steps.count, title: step.title, path: step.path,
                                                context: Claude.taskResume(plan: plan.rawPlan, written: plan.written(before: i)))
            guard task != nil else { return }
            task?.plan.applyStep(i, text)
            if task?.plan.steps[i].code.isEmpty ?? false { task?.failed.insert(i) }
        } catch {
            if task != nil { task?.failed.insert(i) }
        }
    }

    private func writeWrapUp() async {
        guard let plan = task?.plan else { return }
        let n = plan.steps.count
        task?.failed.remove(n)
        do {
            let text = try await lane.wrapUp(context: Claude.taskResume(plan: plan.rawPlan, written: plan.written(before: n)))
            guard task != nil else { return }
            task?.plan.applyWrapUp(text)
            if !(task?.isReady(n) ?? true) { task?.failed.insert(n) }
        } catch {
            if task != nil { task?.failed.insert(n) }
        }
    }

    /// Writes a page again after it failed.
    func retry(_ page: Int) {
        guard let state = task, !taskBusy, page <= state.plan.steps.count else { return }
        taskBusy = true
        stepRunner = Task {
            if page < state.plan.steps.count { await writeStep(page) } else { await writeWrapUp() }
            taskBusy = false
        }
    }

    /// Done, next. A live answer or a check shown over the task is put away first.
    func nextStep() {
        guard task != nil else { return }
        if task?.interruption != nil { task?.interruption = nil; return }
        if task?.lastCheck != nil { task?.lastCheck = nil; return }
        if task?.edits != nil { task?.edits = nil; return }
        task?.advance()
    }

    func previousStep() {
        guard task != nil else { return }
        if task?.interruption != nil { task?.interruption = nil; return }
        if task?.lastCheck != nil { task?.lastCheck = nil; return }
        if task?.edits != nil { task?.edits = nil; return }
        task?.back()
    }

    // MARK: Looking at the candidate's editor during a task

    /// How the front window is captured; tests give it a fixed picture.
    @ObservationIgnored var grabWindow: () async throws -> Data = { try await WindowShot.capture() }
    @ObservationIgnored private var seenImages: [String: Data] = [:]  // a file's last screenshot, memory only
    private(set) var checkBusy = false

    func dismissCheck() { task?.lastCheck = nil }
    func jumpAhead() { task?.jumpAhead() }

    private func look(_ what: String, _ work: (TaskState) async throws -> Void) async {
        guard let state = task else { return }
        guard !checkBusy else { notice = "Already looking at your screen."; return }
        checkBusy = true
        task?.lookingAt = what
        defer { checkBusy = false; task?.lookingAt = nil }
        do { try await work(state) } catch { notice = error.localizedDescription }
    }

    /// Reads the editor tab on screen and compares it with the step and the requirements.
    func checkMyCode() async {
        await look("Checking your code") { state in
            let png = try await grabWindow()
            let step = min(state.current, max(0, state.plan.steps.count - 1))
            let raw = try await lane.check(Claude.taskCheckRequest(plan: state.plan, step: step), images: [png])
            guard task != nil else { return }
            let result = CheckResult.parse(raw, step: step)
            guard result != CheckResult(step: step, time: result.time) else {
                notice = "Could not read that screen. Bring the editor to the front and try again."
                return
            }
            let name = result.file.isEmpty ? "tab \(seenImages.count + 1)" : result.file
            remember(name, png)
            task?.lastCheck = result
            task?.checks.append(result)
            task?.met.formUnion(result.met)
            wake()
        }
    }

    /// A further screen of the task joins it: new requirements are added to the list.
    func addToTask() async {
        await look("Adding this screen") { state in
            let png = try await grabWindow()
            let added = AddedScreen.parse(try await lane.check(Claude.taskAddRequest(plan: state.plan), images: [png]))
            guard task != nil else { return }
            noteAdded(added, from: "on that screen")
        }
    }

    /// New requirements go in the list and the button to rework the steps appears.
    private func noteAdded(_ added: AddedScreen, from source: String) {
        let known = Set((task?.plan.understood ?? []).map { $0.lowercased() })
        let fresh = added.requirements.filter { !known.contains($0.lowercased()) }
        task?.plan.understood.append(contentsOf: fresh)
        task?.added.append(contentsOf: fresh)
        task?.screenNotes.append(contentsOf: added.notes)
        notice = fresh.isEmpty ? "Nothing new \(source)." : "Requirements updated: \(fresh.count) added."
        wake()
    }

    /// Text copied from the call's chat while a task is open: a change to the task is added to the requirements,
    /// a question is answered as usual.
    func addRequirement(from text: String) async {
        var isQuestion = false
        await look("Reading what you copied") { state in
            let added = AddedScreen.parse(try await lane.check(Claude.taskRequirementTextRequest(plan: state.plan, text: text), images: []))
            guard task != nil else { return }
            if added.isQuestion { isQuestion = true } else { noteAdded(added, from: "in that text") }
        }
        if isQuestion { await explain(heard: text) }
    }

    // MARK: A requirement said aloud during a task

    var suggestionSeconds = 20.0
    @ObservationIgnored private var suggestBusy = false
    @ObservationIgnored private var suggestExpiry: Task<Void, Never>?

    /// While a task is open, a longer line from the interviewer is read for a change to the task. It is only offered:
    /// nothing is added until the candidate presses the button.
    private func watchForRequirement(_ line: Line) {
        guard task != nil, autoAnswer,
              line.speaker == .them || !lines.contains(where: { $0.speaker == .them }),
              line.text.split(separator: " ").count >= 4 else { return }
        Task { await suggestRequirement(from: line.text) }
    }

    func suggestRequirement(from text: String) async {
        guard let state = task, !suggestBusy else { return }
        suggestBusy = true
        defer { suggestBusy = false }
        let reply = try? await lane.check(Claude.taskSpokenRequest(plan: state.plan, line: text), images: [])
        guard task != nil, let said = SpokenRequirement.parse(reply) else { return }
        let known = Set((task?.plan.understood ?? []).map { $0.lowercased() })
        guard !known.contains(said.lowercased()) else { return }
        task?.suggested = said
        wake()
        suggestExpiry?.cancel()
        suggestExpiry = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(suggestionSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            task?.suggested = nil
        }
    }

    func acceptSuggestion() {
        guard let said = task?.suggested else { return }
        ignoreSuggestion()
        noteAdded(AddedScreen(requirements: [said]), from: "in that sentence")
    }

    func ignoreSuggestion() {
        suggestExpiry?.cancel()
        task?.suggested = nil
    }

    func dismissRework() { task?.added = [] }
    func dismissEdits() { task?.edits = nil }

    /// Rewrites the steps still to do after requirements were added. The steps being written are stopped first; the
    /// steps typed so far stay as they are, and what must change in them is listed for the candidate.
    func reworkSteps() async {
        guard let first = task, !first.added.isEmpty, !first.reworking else { return }
        task?.reworking = true
        stepRunner?.cancel()
        await stepRunner?.value
        stepRunner = nil
        guard let state = task else { return }  // the task ended meanwhile
        taskBusy = true
        let from = min(state.current, state.plan.steps.count)
        let request = Claude.taskReworkRequest(requirements: state.added, plan: state.plan, from: from, seen: state.checks.last)
        do {
            let text = try await lane.rework(request, context: Claude.taskResume(plan: state.plan.rawPlan, written: state.plan.written(before: from)))
            guard task != nil else { return }
            let r = Rework.parse(text)
            guard !r.steps.isEmpty else {
                task?.reworking = false
                taskBusy = false
                notice = "Could not read the reworked steps. Try again."
                return
            }
            task?.plan.applyRework(r, from: from, requirements: state.added)
            task?.edits = r.edits
            task?.reworkSay = r.say
            task?.added = []
            if var t = task {  // changed on a copy: reading task inside its own modification is an exclusivity error
                t.failed = t.failed.filter { $0 < from }
                t.done = t.done.filter { $0 < from }
                task = t
            }
            task?.reworking = false
            explanations.append(Explanation(time: Date(), question: "Rework: \(state.added.joined(separator: "; "))", answer: TaskPlan.forNotes(text)))
            wake()
            stepRunner = Task { await writeSteps(from: from) }
        } catch {
            guard task != nil else { return }
            task?.reworking = false
            taskBusy = false
            notice = "Claude could not rework the steps: \(error.localizedDescription)"
        }
    }

    /// The files looked at so far, compared with each other.
    func checkWiring() async {
        guard let state = task, state.seenFiles.count >= 2 else {
            notice = "Check at least two files first, one at a time."
            return
        }
        await look("Checking how the files fit") { state in
            let files = state.seenFiles
            let images = files.compactMap { seenImages[$0] }
            let raw = try await lane.check(Claude.taskWiringRequest(plan: state.plan, files: files), images: images, fresh: true)
            guard task != nil else { return }
            let items = (TaskPlan.sections(raw).first { $0.0 == "wiring" }?.1 ?? []).map(TaskPlan.clean).filter { !$0.isEmpty }
            task?.wiring = items.map { $0.lowercased() } == ["ok"] ? [] : items
        }
    }

    /// Keeps a file's screenshot for the wiring check, at most four files.
    private func remember(_ name: String, _ png: Data) {
        seenImages[name] = png
        if task?.seenFiles.contains(name) == false { task?.seenFiles.append(name) }
        while (task?.seenFiles.count ?? 0) > 4, let oldest = task?.seenFiles.removeFirst() { seenImages[oldest] = nil }
    }

    func putAwayInterruption() { task?.interruption = nil }

    /// Closes the task: what was written goes to the notes, and the bar comes back.
    func endTask() {
        guard let state = task else { return }
        stepRunner?.cancel()
        stepRunner = nil
        suggestExpiry?.cancel()
        lane.stop()
        if state.plan.hasSolution {
            explanations.append(Explanation(time: Date(), question: "Solution: \(state.label)", answer: state.plan.solutionForNotes))
        }
        task = nil
        seenImages = [:]
        taskBusy = false
    }

    private func addTaskCard(_ question: String) -> UUID {
        var card = AnswerCard(time: Date(), question: question)
        card.isPlan = true
        cards.append(card)
        if cards.count > 10 { cards.removeFirst(cards.count - 10) }
        wake()
        return card.id
    }

    private func finishTaskCard(_ id: UUID, text: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].text = text
        cards[i].loading = false
        cards[i].seconds = Date().timeIntervalSince(cards[i].time)
        wake(extra: Double(cards[i].parts.speakSeconds))
    }

    /// `heard` is a question the lead asked (auto answer) or one copied from the chat; `images` are screenshots to
    /// answer; with neither, it is the button, shortcut or typed question.
    func explain(heard: String? = nil, images: [Data] = []) async {
        guard !explaining else { return }  // shortcut: an auto answer is dropped while another one runs
        let q = images.isEmpty ? (heard ?? question.trimmingCharacters(in: .whitespaces))
            : images.count == 1 ? "From screenshot" : "From \(images.count) screenshots"
        guard heard != nil || !images.isEmpty || !q.isEmpty || !lines.isEmpty else { answer = "Nothing transcribed yet."; return }
        if heard == nil && images.isEmpty { question = "" }
        explaining = true
        defer { explaining = false }
        answer = ""  // the card shows a spinner until the new answer arrives, not the previous answer
        notice = nil
        answerTitle = heard == nil ? "Explanation" : "He asked: \u{201C}\(q)\u{201D}"
        let began = Date()
        // a copied question can be long, so the card shows only the start of it
        let shown = q.count > 300 ? String(q.prefix(300)) + "\u{2026}" : q
        let card = AnswerCard(time: began, question: q.isEmpty ? "The last minute of the call" : shown)
        cards.append(card)
        if task != nil { task?.interruption = card.id }  // a live answer while a task is open shows over it
        retain(card.id, question: q, images: images)
        if cards.count > 10 { cards.removeFirst(cards.count - 10) }
        wake()
        await askClaude(q, images: images)
        var readTime = 0.0
        if let i = cards.firstIndex(where: { $0.id == card.id }) {
            cards[i].text = answer
            cards[i].loading = false
            cards[i].seconds = Date().timeIntervalSince(began)
            readTime = Double(cards[i].parts.speakSeconds)
        }
        wake(extra: readTime)  // the bar stays open while you read the script out
    }

    /// The Claude process, started on first use and renewed after 25 questions so its
    /// conversation cannot grow without limit. Nil if it cannot start.
    private func ensureChat() -> ClaudeChat? {
        if let chat, chat.alive, chat.turns < 25 { return chat }
        chat?.stop()
        let next = Claude.interviewChat(knowledge: knowledge)
        do { try next.start() } catch { chat = nil; chatReady = false; return nil }
        chat = next
        chatReady = true
        // a new process knows nothing yet, so it is given the last 3 minutes of the call
        sent = Set(lines.filter { Date().timeIntervalSince($0.start) > 180 }.map(\.id))
        return next
    }

    /// A fast answer (Sonnet) from the running chat, which already knows the call so
    /// far and only gets the new lines. If the chat fails, one slow one-shot call answers instead.
    private func askClaude(_ q: String, images: [Data]) async {
        let screens = images.count == 1 ? "The attached image is a screenshot" : "The attached images are screenshots, in order (each may overlap the one before),"
        let ask = !images.isEmpty
            ? screens + " of the window I am looking at during the interview. Answer what is being asked; for a coding task, solve it fully. If they show no question, say so in the first Key points bullet."
            : q.isEmpty ? "Answer the interviewer's most recent question." : "Question: \(q)"
        func send(_ chat: ClaudeChat) async throws -> String {
            let fresh = lines.filter { !sent.contains($0.id) }
            sent.formUnion(fresh.map(\.id))
            return try await chat.ask("New in the call since your last answer:\n\(Notes.transcript(fresh))\n\n\(ask)", images: images)
        }
        do {
            guard let chat = ensureChat() else { throw ChatError.dead }
            answer = try await send(chat)
        } catch {
            chat?.stop()  // the next question starts a new process
            chat = nil
            chatReady = false
            if !images.isEmpty {  // the slower route cannot take a picture, so it gets one more try on a fresh process
                do {
                    guard let retry = ensureChat() else { throw ChatError.dead }
                    answer = try await send(retry)
                } catch {
                    chat?.stop()
                    chat = nil
                    chatReady = false
                    answer = "Claude failed: \(error.localizedDescription). Press the button again."
                    explanations.append(Explanation(time: Date(), question: q, answer: answer))
                    return
                }
                explanations.append(Explanation(time: Date(), question: q, answer: AnswerParts.split(answer).body))
                lastQA = (Date(), q.isEmpty ? "the previous question" : q, answer)
                return
            }
            notice = "Claude was slow, so this answer took the longer route."
            let call = "\n\nCall so far:\n\(Notes.transcript(lines))"
            // shortcut: "follow-up" is only "soon after the last answer", not same-topic
            let prev = lastQA.flatMap { Date().timeIntervalSince($0.time) < 120 ? $0 : nil }
            let earlier = prev.map { "\nEarlier you answered \"\($0.q)\" with:\n\($0.a)\n" } ?? ""
            do { answer = try await Claude.interview("\(Claude.fast)\(earlier)\(ask)\(call)", model: "sonnet", knowledge: knowledge) }
            catch { answer = "Claude failed: \(error.localizedDescription)" }
        }
        explanations.append(Explanation(time: Date(), question: q, answer: AnswerParts.split(answer).body))
        lastQA = (Date(), q.isEmpty ? "the previous question" : q, answer)
    }

    /// Collects question lines from Them, then answers once he has been quiet for a moment (0.6 s after a
    /// "?", 2.5 s after a line cut mid-sentence, 1.5 s otherwise).
    private func watchForQuestion(_ line: Line) {
        // On a phone call or speaker the other person only reaches the mic, so every line is Me.
        // shortcut: until a Them line has been heard, Me questions count too (the user's own can trigger it)
        let calls = line.speaker == .them || !lines.contains { $0.speaker == .them }
        guard autoAnswer, calls else { return }
        let isQuestion = QuestionDetector.isQuestion(line.text)
        // a 6 s cut can split a long question, so lines that follow it join it for up to 8 s
        guard isQuestion || (!asked.isEmpty && Date().timeIntervalSince(askedSince) < 8) else { return }
        askTask?.cancel()
        if asked.isEmpty {
            askedSince = Date()
            // the line before it is likely its first half
            if let prev = lines.last(where: { $0.speaker == line.speaker && $0.start < line.start }),
               line.start.timeIntervalSince(prev.start) < 8 { asked.append(prev.text) }
        }
        asked.append(line.text)
        pendingQuestion = asked.joined(separator: " ")
        wake()  // a collapsed bar opens as soon as he starts asking
        // a line with no full stop was cut mid-sentence, so its rest is still being transcribed
        let cut = !(line.text.trimmingCharacters(in: .whitespaces).last.map { ".?!".contains($0) } ?? true)
        let asksOutright = line.text.trimmingCharacters(in: .whitespaces).hasSuffix("?")
        let wait: Double = cut ? 2.5 : asksOutright ? 0.6 : 1.5
        askTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, running else { return }
            let q = asked.joined(separator: " ")
            asked = []
            pendingQuestion = ""
            // shortcut: a question inside the cooldown is skipped
            guard Date().timeIntervalSince(lastAuto) > 8 else { return }
            lastAuto = Date()
            await explain(heard: q)
        }
    }

    /// Summarises the call and writes the notes file; a failed summary is noted in the file.
    func finish() async {
        summarizing = true
        defer { summarizing = false }
        var summary = "No speech was captured."
        if !lines.isEmpty {
            let call = "\n\nCall:\n\(Notes.transcript(lines))"
            do {
                summary = try await Claude.interview("\(Claude.interviewSummary)\(call)", model: "sonnet")
            } catch { summary = "**Summary failed:** \(error.localizedDescription)" }
        }
        let md = Notes.markdown(start: startedAt, end: Date(), summary: summary, explanations: explanations, lines: lines)
        do { notesURL = try Notes.write(md, start: startedAt) } catch { fputs("notes write failed: \(error)\n", stderr) }
    }

    func toggleMute() { if running { muted.toggle() } }

    private func transcribe(_ speaker: Speaker, _ chunk: Chunk) {
        if muted && speaker == .me { return }  // dropped before whisper, so nothing is transcribed or sent on
        inflight.append(Task { @MainActor in
            guard let text = try? await whisper.transcribe(encodeWAV(chunk.samples)) else { return }
            let line = Line(start: chunk.start, speaker: speaker, text: text)
            // chunks from the two sources finish out of order, so insert by start time
            lines.insert(line, at: lines.firstIndex { $0.start > line.start } ?? lines.endIndex)
            onLine?(line)
            watchForQuestion(line)
            watchForRequirement(line)
        })
    }
}
