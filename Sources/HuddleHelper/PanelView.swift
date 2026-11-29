import AppKit
import SwiftUI

struct PanelView: View {
    @Bindable var session: Session
    @FocusState private var questionFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            transcriptCard
            askSection
            if !session.answer.isEmpty || session.explaining {
                answerCard
            }
            footer
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.backgroundDefault)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Huddle Helper")
                .font(Theme.bodySSemiBold)
                .foregroundStyle(Theme.textPrimary)
            if session.running {
                Text("LIVE")
                    .font(Theme.body2XSSemiBold)
                    .foregroundStyle(Theme.onBrand)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(Theme.tagLive)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            Spacer()
            if session.running {
                Button("Stop") { Task { await session.toggle() } }
                    .buttonStyle(Theme.SecondaryButtonStyle())
            } else {
                Button("Start") { Task { await session.toggle() } }
                    .buttonStyle(Theme.PrimaryButtonStyle())
            }
            Text("⌃⌥S")
                .font(Theme.bodyXSRegular)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var transcriptCard: some View {
        ScrollViewReader { proxy in
            if session.lines.isEmpty {
                Text("Press Start (⌃⌥S) to begin captions")
                    .font(Theme.bodySRegular)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .multilineTextAlignment(.center)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(session.lines) { lineView($0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: session.lines.count) {
                    if let last = session.lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.backgroundSubtle)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(Theme.strokeSecondary, lineWidth: 1))
    }

    private func lineView(_ line: Line) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Notes.ist(line.start, "HH:mm:ss"))
                .font(Theme.timestamp)
                .foregroundStyle(Theme.textTertiary)
            Text(line.speaker.rawValue)
                .font(Theme.bodyXSSemiBold)
                .foregroundStyle(line.speaker == .them ? Theme.textBrandSubtle : Theme.textSecondary)
                .frame(width: 36, alignment: .leading)
            Text(line.text)
                .font(Theme.bodySRegular)
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var askSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField("", text: $session.question)
                    .textFieldStyle(Theme.TextFieldStyle(
                        placeholder: "Ask about the call (optional)",
                        isEmpty: session.question.isEmpty,
                        focused: questionFocused))
                    .focused($questionFocused)
                    .onSubmit { Task { await session.explain() } }
                Button("Explain") { Task { await session.explain() } }
                    .buttonStyle(Theme.PrimaryButtonStyle(isLoading: session.explaining))
                    .disabled(session.explaining)
            }
            Text("⌃⌥E")
                .font(Theme.bodyXSRegular)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private var answerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Explanation")
                .font(Theme.bodyXSSemiBold)
                .foregroundStyle(Theme.textBrandSubtle)
            if answerScrolls {
                ScrollView {
                    answerText
                }
                .frame(height: 180)
            } else {
                answerText
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.backgroundCalloutBrand)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(Theme.strokeBrandSubtle, lineWidth: 1))
    }

    private var answerText: some View {
        Text(markdown)
            .font(Theme.bodySRegular)
            .foregroundStyle(Theme.textPrimary)
            .textSelection(.enabled)
    }

    private var markdown: AttributedString {
        var text = session.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: "(?m)^([ \t]*)[-*] ", with: "$1• ", options: .regularExpression)
        return (try? AttributedString(markdown: text,
                                      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    private var answerScrolls: Bool {
        let ns = NSMutableAttributedString(attributedString: NSAttributedString(markdown))
        ns.addAttribute(.font, value: NSFont(name: "Inter", size: 14) ?? NSFont.systemFont(ofSize: 14),
                        range: NSRange(location: 0, length: ns.length))
        let width: CGFloat = 420 - 2 * 16 - 2 * 12  // panel width minus panel padding minus card padding
        let rect = ns.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude),
                                   options: [.usesLineFragmentOrigin, .usesFontLeading] as NSString.DrawingOptions)
        return ceil(rect.height) > 180
    }

    @ViewBuilder
    private var footer: some View {
        if session.summarizing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Writing summary…")
                    .font(Theme.bodyXSRegular)
                    .foregroundStyle(Theme.textSecondary)
            }
        } else if let url = session.notesURL {
            Link(destination: url) {
                Text("Notes saved: \(url.lastPathComponent)")
                    .font(Theme.bodyXSRegular)
                    .foregroundStyle(Theme.textLink)
            }
            .buttonStyle(.plain)
        }
    }
}
