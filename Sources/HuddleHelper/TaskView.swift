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
                        if let card = session.cards.first(where: { $0.id == task.interruption }) { interruption(card) }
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
                ForEach(Array(task.plan.understood.enumerated()), id: \.offset) { _, line in
                    Text(line).font(inter(13)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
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
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Theme.barBackground.opacity(session.opacity))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
