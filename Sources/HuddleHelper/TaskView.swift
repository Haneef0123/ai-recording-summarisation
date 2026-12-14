import AppKit
import SwiftUI

/// A build task in the right-hand column: one step at a time with its file and code and what to say, a live answer
/// over it when the interviewer asks something, the requirements and files folded away, and Back / Done, next.
struct TaskView: View {
    @Bindable var session: Session
    @State private var showRequirements = false
    @State private var showFiles = false

    private func inter(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom("Inter", size: size * session.textScale).weight(weight)
    }
    private var hairline: some View { Rectangle().fill(Theme.strokeSecondary).frame(height: 1) }

    var body: some View {
        if let task = session.task {
            VStack(spacing: 0) {
                header(task)
                hairline
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let notice = session.notice { noticeBanner(notice) }
                        if let what = task.lookingAt { looking(what) }
                        if task.reworking { looking("Reworking the steps") }
                        if let check = task.lastCheck { checkCard(check, task) }
                        if let edits = task.edits { editsCard(edits, task) }
                        if let card = session.cards.first(where: { $0.id == task.interruption }) { interruption(card) }
                        if let said = task.suggested { suggestion(said) }
                        if !task.added.isEmpty, !task.reworking { reworkOffer(task) }
                        progress(task)
                        if task.onWrapUp { wrapUp(task) } else { step(task, task.current) }
                        folded(task)
                    }
                    .padding(16)
                }
                hairline
                footer(task)
            }
            .background(Theme.backgroundDefault.opacity(session.opacity))
        }
    }

    // MARK: Pieces

    private func card<Content: View>(highlighted: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill((highlighted ? Theme.suggestionBackground : Theme.backgroundSubtle).opacity(session.opacity)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(highlighted ? Theme.suggestionBorder : Theme.strokeSecondary, lineWidth: 1))
    }

    private func label(_ text: String) -> some View {
        Text(text).font(inter(12)).foregroundStyle(Theme.textDim)
    }

    private func header(_ task: TaskState) -> some View {
        HStack(spacing: 10) {
            Text("Live coding").font(inter(12, .semibold))
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Theme.suggestionBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.suggestionBorder, lineWidth: 1))
            Text(task.label).font(inter(13, .semibold)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 15)) { context in
                Text("\(max(0, Int(context.date.timeIntervalSince(task.started) / 60))) min")
                    .font(inter(12)).foregroundStyle(Theme.textSecondary)
            }
            Button("End task") { session.endTask() }.buttonStyle(Theme.SecondaryButtonStyle(isLoading: false))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Theme.barBackground.opacity(session.opacity))
    }

    private func progress(_ task: TaskState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(task.onWrapUp ? "Wrap-up" : "Step \(task.current + 1) of \(task.plan.steps.count)").font(inter(13))
                Spacer()
                Text("\(task.done.count) of \(task.pageCount) done").font(inter(12)).foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 4) {
                ForEach(0..<task.pageCount, id: \.self) { i in
                    Capsule()
                        .fill(task.done.contains(i) ? Theme.tagOk : i == task.current ? Theme.textPrimary : Theme.strokeTertiary.opacity(0.5))
                        .frame(height: 4)
                }
            }
        }
    }

    private func step(_ task: TaskState, _ i: Int) -> some View {
        let step = task.plan.steps[i]
        let kind = task.plan.files.first { $0.path == step.path }?.kind.lowercased() ?? ""
        return VStack(alignment: .leading, spacing: 16) {
            card {
                HStack {
                    label(kind.hasPrefix("new") ? "New file" : kind.hasPrefix("edit") ? "Edit this file" : "Step \(i + 1)")
                    Spacer()
                    if !step.code.isEmpty {
                        Button { copy(step.code) } label: { Label("Copy step", systemImage: "doc.on.doc") }
                            .buttonStyle(.plain).font(inter(12)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Text(step.title).font(inter(16, .semibold)).fixedSize(horizontal: false, vertical: true)
                if !step.path.isEmpty {
                    HStack(spacing: 8) {
                        Text(step.path).font(.system(size: 12 * session.textScale, design: .monospaced))
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Theme.controlFill.opacity(session.opacity), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.controlStroke, lineWidth: 1))
                        if !step.place.isEmpty { Text(step.place).font(inter(12)).foregroundStyle(Theme.textSecondary) }
                    }
                }
                if !step.code.isEmpty {
                    codeBlock(step.code)
                } else if task.failed.contains(i) {
                    failed(i)
                } else {
                    writing
                }
            }
            if !step.say.isEmpty {
                card {
                    label("Say it")
                    Text(step.say).font(inter(14)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func wrapUp(_ task: TaskState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if task.isReady(task.plan.steps.count) {
                if !task.plan.check.isEmpty {
                    card {
                        label("Check before you finish")
                        ForEach(Array(task.plan.check.enumerated()), id: \.offset) { _, line in
                            Text("\u{2022} \(line)").font(inter(13)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !task.plan.talkTrack.isEmpty {
                    card {
                        label("Say it")
                        Text(task.plan.talkTrack.joined(separator: " ")).font(inter(14)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if task.failed.contains(task.plan.steps.count) {
                card { failed(task.plan.steps.count) }
            } else {
                card { label("Check before you finish"); writing }
            }
        }
    }

    private func codeBlock(_ code: String) -> some View {
        ScrollView(.horizontal) {
            Text(code)
                .font(.system(size: 12 * session.textScale, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .background(Theme.backgroundDefault.opacity(session.opacity), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.strokeSecondary, lineWidth: 1))
    }

    private var writing: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Writing the code\u{2026}").font(inter(13)).foregroundStyle(Theme.textSecondary)
        }
        .padding(.vertical, 6)
    }

    private func failed(_ page: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This part could not be written.").font(inter(13)).foregroundStyle(Theme.noticeText)
            Button("Try again") { session.retry(page) }
                .buttonStyle(Theme.SecondaryButtonStyle(isLoading: session.taskBusy)).disabled(session.taskBusy)
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        Button { session.notice = nil } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                Text(text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(inter(12, .semibold)).foregroundStyle(Theme.noticeText)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.noticeBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func looking(_ what: String) -> some View {
        card {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("\(what)\u{2026}").font(inter(13)).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// What a look at the editor found: what is right, what differs, what is missing, a fix, and a way to jump ahead.
    private func checkCard(_ result: CheckResult, _ task: TaskState) -> some View {
        card(highlighted: true) {
            HStack {
                Text("Checked").font(inter(12, .semibold)).foregroundStyle(Theme.textLink)
                if !result.file.isEmpty {
                    Text(result.file).font(.system(size: 12 * session.textScale, design: .monospaced)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer()
                Text("step \(result.step + 1)").font(inter(12)).foregroundStyle(Theme.textSecondary)
            }
            if result.isClean && result.differs.isEmpty && result.done.isEmpty {
                Text("Nothing to report.").font(inter(13))
            }
            ForEach(Array(result.done.enumerated()), id: \.offset) { _, line in
                resultRow("\u{2713}", line, Theme.tagOk)
            }
            ForEach(Array(result.differs.enumerated()), id: \.offset) { _, line in
                resultRow("\u{2248}", line, Theme.textSecondary)
            }
            ForEach(Array(result.missing.enumerated()), id: \.offset) { _, line in
                resultRow("!", line, Theme.noticeText)
            }
            if !result.fix.isEmpty {
                label("Fix")
                codeBlock(result.fix)
                Button { copy(result.fix) } label: { Label("Copy fix", systemImage: "doc.on.doc") }
                    .buttonStyle(.plain).font(inter(12)).foregroundStyle(Theme.textSecondary)
            }
            if task.offersJump, let a = result.ahead {
                Button("Steps through \(a) are done: go to \(a < task.plan.steps.count ? "step \(a + 1)" : "the wrap-up")") { session.jumpAhead() }
                    .buttonStyle(Theme.PrimaryButtonStyle())
            }
            Button("Dismiss") { session.dismissCheck() }.buttonStyle(Theme.SecondaryButtonStyle(isLoading: false))
        }
    }

    /// A sentence the interviewer said that sounds like a new requirement; nothing is added until it is accepted.
    private func suggestion(_ said: String) -> some View {
        card {
            Text("Did he add a requirement?").font(inter(12, .semibold)).foregroundStyle(Theme.textLink)
            Text(said).font(inter(13)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Add it") { session.acceptSuggestion() }.buttonStyle(Theme.PrimaryButtonStyle())
                Button("Ignore") { session.ignoreSuggestion() }.buttonStyle(Theme.SecondaryButtonStyle(isLoading: false))
            }
        }
    }

    /// Requirements were added: the steps still to do can be reworked.
    private func reworkOffer(_ task: TaskState) -> some View {
        let from = min(task.current, task.plan.steps.count)
        let count = task.plan.steps.count
        let title = from >= count ? "Add the steps for it" : from + 1 == count ? "Rework step \(count)" : "Rework steps \(from + 1) to \(count)"
        return card(highlighted: true) {
            Text(task.added.count == 1 ? "New requirement" : "New requirements").font(inter(12, .semibold)).foregroundStyle(Theme.textLink)
            ForEach(Array(task.added.enumerated()), id: \.offset) { _, line in
                Text(line).font(inter(13)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button(title) { Task { await session.reworkSteps() } }.buttonStyle(Theme.PrimaryButtonStyle())
                Button("Not now") { session.dismissRework() }.buttonStyle(Theme.SecondaryButtonStyle(isLoading: false))
            }
        }
    }

    /// The steps were reworked: what to change in the code already typed, and a sentence to say about it.
    private func editsCard(_ edits: [String], _ task: TaskState) -> some View {
        card(highlighted: true) {
            Text(edits.isEmpty ? "Steps reworked" : "Change what you've typed").font(inter(12, .semibold)).foregroundStyle(Theme.textLink)
            if edits.isEmpty {
                Text("Nothing you have typed needs to change.").font(inter(13))
            }
            ForEach(Array(edits.enumerated()), id: \.offset) { _, line in
                resultRow("\u{2192}", line, Theme.noticeText)
            }
            if !task.reworkSay.isEmpty {
                label("You can say")
                Text(task.reworkSay).font(inter(13)).fixedSize(horizontal: false, vertical: true)
            }
            Button("Done") { session.dismissEdits() }.buttonStyle(Theme.PrimaryButtonStyle())
        }
    }

    private func resultRow(_ mark: String, _ text: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(mark).font(inter(13, .semibold)).foregroundStyle(color).frame(width: 14)
            Text(text).font(inter(13)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The interviewer asked something: the answer shows over the task until it is put away.
    private func interruption(_ answer: AnswerCard) -> some View {
        card(highlighted: true) {
            Text("He just asked").font(inter(12, .semibold)).foregroundStyle(Theme.textLink)
            Text(answer.question).font(inter(13, .semibold)).fixedSize(horizontal: false, vertical: true)
            if answer.loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Working on it\u{2026}").font(inter(13)).foregroundStyle(Theme.textSecondary)
                }
            } else {
                let parts = answer.parts
                if !parts.script.isEmpty {
                    Text(parts.script.joined(separator: " ")).font(inter(14)).fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(Array(parts.keyPoints.enumerated()), id: \.offset) { _, point in
                        Text("\u{2022} \(point)").font(inter(13)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button("Back to my task  \u{2303}\u{2325}]") { session.putAwayInterruption() }
                    .buttonStyle(Theme.PrimaryButtonStyle())
            }
        }
    }

    private func folded(_ task: TaskState) -> some View {
        VStack(spacing: 0) {
            foldRow("Requirements", count: task.plan.understood.count, open: $showRequirements) {
                ForEach(Array(task.plan.understood.enumerated()), id: \.offset) { i, line in
                    let met = task.met.contains(i + 1)
                    Text((met ? "\u{2713} " : "") + line).font(inter(13))
                        .foregroundStyle(met ? Theme.tagOk : Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(task.screenNotes.enumerated()), id: \.offset) { _, line in
                    Text("Note: \(line)").font(inter(13)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(task.plan.unclear.enumerated()), id: \.offset) { _, line in
                    Text("Unclear: \(line)").font(inter(13)).foregroundStyle(Theme.noticeText).fixedSize(horizontal: false, vertical: true)
                }
            }
            foldRow("Files", count: task.plan.files.count, open: $showFiles) {
                ForEach(Array(task.plan.files.enumerated()), id: \.offset) { _, file in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.path).font(.system(size: 12 * session.textScale, design: .monospaced))
                        Text([file.kind, file.purpose].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                            .font(inter(12)).foregroundStyle(Theme.textSecondary)
                    }
                }
                if !task.seenFiles.isEmpty {
                    Text("Looked at: " + task.seenFiles.joined(separator: ", ")).font(inter(12)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if task.seenFiles.count >= 2 {
                    Button("Check how the files fit") { Task { await session.checkWiring() } }
                        .buttonStyle(Theme.SecondaryButtonStyle(isLoading: session.checkBusy)).disabled(session.checkBusy)
                }
                if let wiring = task.wiring {
                    if wiring.isEmpty {
                        Text("\u{2713} The files fit together.").font(inter(13)).foregroundStyle(Theme.tagOk)
                    } else {
                        ForEach(Array(wiring.enumerated()), id: \.offset) { _, line in
                            Text("! \(line)").font(inter(13)).foregroundStyle(Theme.noticeText).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private func foldRow<Content: View>(_ title: String, count: Int, open: Binding<Bool>,
                                        @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Theme.strokeSecondary).frame(height: 1)
            Button { open.wrappedValue.toggle() } label: {
                HStack {
                    Text(title).font(inter(13))
                    Spacer()
                    Text("\(count)").font(inter(13)).foregroundStyle(Theme.textSecondary)
                    Image(systemName: open.wrappedValue ? "chevron.up" : "chevron.down").font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open.wrappedValue {
                VStack(alignment: .leading, spacing: 8) { content() }.padding(.bottom, 10)
            }
        }
    }

    private func footer(_ task: TaskState) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button("Check my code  \u{2303}\u{2325}W") { Task { await session.checkMyCode() } }
                    .buttonStyle(Theme.SecondaryButtonStyle(isLoading: session.checkBusy)).disabled(session.checkBusy)
                Button("Add screen  \u{2303}\u{2325}\u{21E7}W") { Task { await session.addToTask() } }
                    .buttonStyle(Theme.SecondaryButtonStyle(isLoading: false)).disabled(session.checkBusy)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if task.current > 0 {
                    Button("Back  \u{2303}\u{2325}[") { session.previousStep() }.buttonStyle(Theme.SecondaryButtonStyle(isLoading: false))
                }
                Spacer(minLength: 0)
                if task.isLast {
                    Button("Finish") { session.task?.advance(); session.endTask() }.buttonStyle(Theme.PrimaryButtonStyle())
                } else {
                    Button("Done, next  \u{2303}\u{2325}]") { session.nextStep() }.buttonStyle(Theme.PrimaryButtonStyle())
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Theme.barBackground.opacity(session.opacity))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
