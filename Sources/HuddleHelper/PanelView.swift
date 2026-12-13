import AppKit
import SwiftUI

/// A wide, short reading bar for under the webcam: the question, key points, the script to read,
/// and the earlier answers as chips.
struct PanelView: View {
    @Bindable var session: Session
    @FocusState private var askFocused: Bool
    @State private var showTranscript = false
    @State private var showSettings = false

    private func inter(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom("Inter", size: size * session.textScale).weight(weight)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            banners
            questionLine
            readingArea
            bottomBar
        }
        .frame(minWidth: 720, maxWidth: .infinity, minHeight: 240, maxHeight: .infinity, alignment: .top)
        .background(Theme.backgroundDefault.opacity(session.opacity))
        .focusable()  // click the panel once and these keys work; the global shortcuts do not need that
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { guard !askFocused else { return .ignored }; session.step(1); return .handled }
        .onKeyPress(.rightArrow) { guard !askFocused else { return .ignored }; session.step(-1); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard !askFocused, let n = Int(press.characters) else { return .ignored }
            let newestFirst = Array(session.cards.reversed())
            guard n <= newestFirst.count else { return .ignored }
            session.select(newestFirst[n - 1].id)
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "npchNPCH")) { press in
            guard !askFocused else { return .ignored }
            switch press.characters.lowercased() {
            case "n": session.jumpToLatest()
            case "p": session.togglePin()
            case "c": copyScript()
            default: session.hideFromShare.toggle()
            }
            return .handled
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 8) {
            if session.running {
                tag(session.muted ? "MIC MUTED" : "LIVE", session.muted ? Theme.textSecondary : Theme.tagLive)
            }
            if session.hideFromShare { tag("HIDDEN", Theme.tagOk, icon: "eye.slash") }
            ticker.frame(maxWidth: .infinity, alignment: .leading)
            Button { session.bumpText(-0.1) } label: { Text("A−").font(inter(12, .semibold)) }
                .buttonStyle(.plain).help("Smaller text")
            Button { session.bumpText(0.1) } label: { Text("A+").font(inter(12, .semibold)) }
                .buttonStyle(.plain).help("Larger text")
            Circle().fill(healthColor).frame(width: 8, height: 8).help(healthHelp)
            iconButton("text.alignleft", help: "Live transcript") { showTranscript.toggle() }
                .popover(isPresented: $showTranscript) { transcript }
            if session.running {
                iconButton("mic.slash", help: "Mute your mic (\u{2325}Space)", active: session.muted) { session.toggleMute() }
                Button("Stop") { Task { await session.toggle() } }.buttonStyle(Theme.SecondaryButtonStyle())
            } else {
                Button("Start") { Task { await session.toggle() } }.buttonStyle(Theme.PrimaryButtonStyle())
            }
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.leading, 30).padding(.trailing, 12).padding(.vertical, 6)  // room for the close button
        .background(Theme.backgroundSubtle.opacity(session.opacity))
    }

    @ViewBuilder private var ticker: some View {
        if session.summarizing {
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Writing summary…") }.font(inter(12))
        } else if !session.running, let url = session.notesURL {
            Link(destination: url) { Text("Notes saved: \(url.lastPathComponent)").font(inter(12)).foregroundStyle(Theme.textLink) }
                .buttonStyle(.plain)
        } else if let line = session.lines.last {
            HStack(spacing: 4) {
                Image(systemName: "mic").font(.system(size: 11))
                Text("\(line.speaker.rawValue): \(line.text)").lineLimit(1).truncationMode(.head)
            }.font(inter(12))
        } else {
            Text(session.running ? "Listening…" : "Press Start (\u{2303}\u{2325}S) to begin").font(inter(12))
        }
    }

    private var healthColor: Color {
        if !session.running { return Theme.strokeTertiary }
        if session.notice != nil { return Theme.noticeText }
        return session.mode == .repo || session.chatReady ? Theme.tagOk : Theme.strokeTertiary
    }

    private var healthHelp: String {
        if !session.running { return "Not listening" }
        if session.notice != nil { return "Claude was slow; answers use the slower route" }
        return session.mode == .repo || session.chatReady ? "Claude and Whisper are ready" : "Claude is starting"
    }

    private func tag(_ text: String, _ color: Color, icon: String? = nil) -> some View {
        HStack(spacing: 3) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .semibold)) }
            Text(text)
        }
        .font(Theme.body2XSSemiBold).foregroundStyle(Theme.onBrand)
        .padding(.vertical, 2).padding(.horizontal, 6)
        .background(color)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func iconButton(_ symbol: String, help: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13))
                .frame(width: 28, height: 26)
                .foregroundStyle(active ? Theme.onBrand : Theme.textSecondary)
                .background(active ? Theme.textSecondary : Color.clear)
                .clipShape(Theme.radius6)
                .overlay(Theme.radius6.stroke(Theme.strokeTertiary, lineWidth: 1))
        }
        .buttonStyle(.plain).help(help)
    }

    // MARK: Banners

    @ViewBuilder private var banners: some View {
        if !session.hideFromShare {
            banner("Visible to screen share \u{00B7} click or press H to hide it", Theme.alarmBackground, Theme.alarmText,
                   icon: "eye") { session.hideFromShare = true }
        }
        if let newer = session.newerWaiting {
            banner("New: \(newer.question) \u{00B7} click or press N", Theme.highlight, Theme.textLink,
                   icon: "arrow.up") { session.jumpToLatest() }
        }
        if let notice = session.notice {
            banner(notice, Theme.noticeBackground, Theme.noticeText, icon: "exclamationmark.triangle") { session.notice = nil }
        }
    }

    private func banner(_ text: String, _ background: Color, _ foreground: Color, icon: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(text).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(inter(12, .semibold)).foregroundStyle(foreground)
            .padding(.horizontal, 14).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
        }
        .buttonStyle(.plain)
    }

    // MARK: Question and reading area

    private var questionLine: some View {
        HStack(spacing: 6) {
            if !session.pendingQuestion.isEmpty {
                Text("He is asking: \(session.pendingQuestion)\u{258D}")
            } else if let card = session.shown {
                Text("Q \u{00B7} \u{201C}\(card.question)\u{201D}").textSelection(.enabled)
                Button { session.question = card.question; askFocused = true } label: { Image(systemName: "pencil") }
                    .buttonStyle(.plain).help("Edit this question and ask again")
            } else {
                Text(" ")
            }
        }
        .font(inter(12)).foregroundStyle(Theme.textSecondary)
        .lineLimit(2).multilineTextAlignment(.center)
        .padding(.horizontal, 16).padding(.top, 8)
        .frame(maxWidth: .infinity)
    }

    private var readingArea: some View {
        Group {
            if let card = session.shown { cardBody(card) }
            else if !session.answer.isEmpty { message(session.answer) }
            else { message(session.running ? "Listening for a question\u{2026}" : "Press Start to begin") }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder private func cardBody(_ card: AnswerCard) -> some View {
        if card.loading {
            thinking(card)
        } else {
            let parts = card.parts
            if card.text.hasPrefix("Claude failed") || (parts.keyPoints.isEmpty && parts.script.isEmpty) {
                message(card.text.isEmpty ? "No answer" : card.text)
            } else if parts.script.isEmpty {
                // Repo mode: only bullets, so they get the middle column
                HStack { Spacer(minLength: 0); bullets(parts.keyPoints, size: 16).frame(maxWidth: 640); Spacer(minLength: 0) }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    keyPoints(parts.keyPoints).frame(width: 190, alignment: .topLeading)
                    script(parts).frame(maxWidth: 560).frame(maxWidth: .infinity)  // centred between two equal columns
                    meta(card, parts).frame(width: 190, alignment: .topTrailing)
                }
            }
        }
    }

    private func keyPoints(_ points: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Key points").font(inter(11)).foregroundStyle(Theme.textSecondary)
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                Text("\(index + 1) \u{00B7} \(point)").font(inter(13)).foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bullets(_ points: [String], size: CGFloat) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    Text("\u{2022} \(point)").font(inter(size)).foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.textSelection(.enabled)
        }
    }

    /// The narrow column to read from; the first sentence is bold and tinted so it is easy to start on.
    private func script(_ parts: AnswerParts) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(parts.script.enumerated()), id: \.offset) { index, sentence in
                    Text(sentence)
                        .font(inter(20, index == 0 ? .semibold : .regular)).foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(index == 0 ? Theme.highlight : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.textSelection(.enabled)
        }
    }

    private func meta(_ card: AnswerCard, _ parts: AnswerParts) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Label("about \(parts.speakSeconds) s", systemImage: "clock")
            if let seconds = card.seconds { Text("ready in \(String(format: "%.1f", seconds)) s") }
            Button { copyScript() } label: { Label("Copy \u{00B7} C", systemImage: "doc.on.doc") }.buttonStyle(.plain)
            Button { session.togglePin() } label: {
                Label(session.viewingID == card.id ? "Pinned \u{00B7} P" : "Pin \u{00B7} P", systemImage: "pin")
            }.buttonStyle(.plain)
        }
        .font(inter(12)).foregroundStyle(Theme.textSecondary)
    }

    private func thinking(_ card: AnswerCard) -> some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 4).fill(Theme.backgroundSubtle).frame(width: 420, height: 14)
            RoundedRectangle(cornerRadius: 4).fill(Theme.backgroundSubtle).frame(width: 340, height: 14)
            RoundedRectangle(cornerRadius: 4).fill(Theme.backgroundSubtle).frame(width: 240, height: 14)
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: .now, by: 0.2)) { context in
                    Text(String(format: "%.1f s", max(0, context.date.timeIntervalSince(card.time))))
                        .font(Theme.timestamp).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func message(_ text: String) -> some View {
        Text(text).font(inter(14)).foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center).textSelection(.enabled)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copyScript() {
        guard let parts = session.shown?.parts, !parts.script.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.script.joined(separator: " "), forType: .string)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Text("History").font(inter(11)).foregroundStyle(Theme.textSecondary)
            if session.cards.isEmpty {
                Text("Answers stay here as chips.").font(inter(12)).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(session.cards.reversed().enumerated()), id: \.element.id) { index, card in
                            chip(index, card)
                        }
                    }
                }
            }
            TextField("", text: $session.question)
                .textFieldStyle(Theme.TextFieldStyle(placeholder: "Ask\u{2026}", isEmpty: session.question.isEmpty,
                                                     focused: askFocused))
                .focused($askFocused)
                .frame(width: 170)
                .onSubmit { Task { await session.explain() } }
            Button("Explain") { Task { await session.explain() } }
                .buttonStyle(Theme.PrimaryButtonStyle(isLoading: session.explaining))
                .disabled(session.explaining)
            iconButton("gearshape", help: "Settings") { showSettings.toggle() }
                .popover(isPresented: $showSettings) { settings }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.backgroundSubtle.opacity(session.opacity))
    }

    private func chip(_ index: Int, _ card: AnswerCard) -> some View {
        let selected = card.id == session.shown?.id
        let question = card.question.count > 24 ? String(card.question.prefix(24)) + "\u{2026}" : card.question
        return Button { session.select(card.id) } label: {
            Text(index == 0 ? "1 \u{00B7} Now" : "\(index + 1) \u{00B7} \(question)")
                .font(inter(12)).lineLimit(1)
                .foregroundStyle(selected ? Theme.onBrand : Theme.textPrimary)
                .padding(.vertical, 3).padding(.horizontal, 10)
                .background(selected ? Theme.backgroundBrand : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? Theme.backgroundBrand : Theme.strokeTertiary, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: Popovers

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Mode", selection: $session.mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Toggle("Auto-answer", isOn: $session.autoAnswer)
            Toggle("Hide from share", isOn: $session.hideFromShare)
            Picker("Look", selection: $session.look) {
                ForEach(Look.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 2) {
                Text("See-through \u{00B7} \(Int((1 - session.opacity) * 100))%").font(Theme.bodyXSRegular)
                Slider(value: $session.opacity, in: 0.4...1)
            }
            Text("Keys when this panel is focused: \u{2190} \u{2192} browse, 1\u{2013}9 pick, N newest, P pin, C copy, H hide. Anywhere: \u{2303}\u{2325}S start or stop, \u{2303}\u{2325}E explain, \u{2325}Space mute mic.")
                .font(Theme.bodyXSRegular).foregroundStyle(Theme.textSecondary)
        }
        .font(Theme.bodySRegular)
        .padding(14).frame(width: 300)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if session.lines.isEmpty { Text("Nothing transcribed yet.").foregroundStyle(Theme.textSecondary) }
                    ForEach(session.lines) { lineView($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: session.lines.count) {
                if let last = session.lines.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
        .padding(12).frame(width: 460, height: 320)
    }

    private func lineView(_ line: Line) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(Notes.ist(line.start, "HH:mm:ss")).font(Theme.timestamp).foregroundStyle(Theme.textTertiary)
            Text(line.speaker.rawValue).font(Theme.bodyXSSemiBold)
                .foregroundStyle(line.speaker == .them ? Theme.textBrandSubtle : Theme.textSecondary)
                .frame(width: 36, alignment: .leading)
            Text(line.text).font(Theme.bodySRegular).foregroundStyle(Theme.textPrimary).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
