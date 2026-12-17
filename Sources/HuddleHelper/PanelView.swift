import AppKit
import SwiftUI

/// A wide, short reading bar for under the webcam: the question, key points, the script to read,
/// and the earlier answers as chips.
struct PanelView: View {
    @Bindable var session: Session
    @FocusState private var askFocused: Bool
    @State private var showTranscript = false
    @State private var showSettings = false
    @State private var grab: DragStart?
    @Environment(\.colorScheme) private var scheme

    private var lineCount: Int { session.shown?.parts.script.count ?? 0 }
    /// The soft tinted layer under the key points and under the whole script.
    private var layer: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.backgroundSubtle.opacity(session.opacity))
    }
    private var hairline: some View { Rectangle().fill(Theme.strokeSecondary).frame(height: 1) }

    private func inter(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom("Inter", size: size * session.textScale).weight(weight)
    }

    var body: some View {
        HStack(spacing: 0) {
            rail
            if session.collapsed {
                EmptyView()
            } else if session.task != nil {
                TaskView(session: session)
            } else {
                VStack(spacing: 0) {
                    topBar
                    banners
                    questionLine
                    readingArea
                    if let card = session.shown, session.offersPlan(card) { planStrip(card) }
                    bottomBar
                }
            }
        }
        .frame(minWidth: session.collapsed ? 44 : session.task == nil ? 720 : 424, maxWidth: .infinity, minHeight: session.collapsed ? 150 : 300, maxHeight: .infinity, alignment: .top)
        .background(Theme.backgroundDefault.opacity(session.opacity))
        .onChange(of: session.collapsed) { showTranscript = false; showSettings = false }  // a popover is its own window and would be left behind
        .focusable()  // click the panel once and these keys work; the global shortcuts do not need that
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { guard !askFocused else { return .ignored }; session.step(1); return .handled }
        .onKeyPress(.rightArrow) { guard !askFocused else { return .ignored }; session.step(-1); return .handled }
        .onKeyPress(.downArrow) { guard !askFocused else { return .ignored }; session.stepLine(1, of: lineCount); return .handled }
        .onKeyPress(.upArrow) { guard !askFocused else { return .ignored }; session.stepLine(-1, of: lineCount); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            guard !askFocused, let n = Int(press.characters) else { return .ignored }
            let newestFirst = Array(session.cards.reversed())
            guard n <= newestFirst.count else { return .ignored }
            session.select(newestFirst[n - 1].id)
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "npchkNPCHK")) { press in
            guard !askFocused else { return .ignored }
            switch press.characters.lowercased() {
            case "n": session.jumpToLatest()
            case "p": session.togglePin()
            case "c": copyScript()
            case "k": copyCode()
            default: session.hideFromShare.toggle()
            }
            return .handled
        }
    }

    // MARK: Rail

    /// The controls, down the left edge: the shortest reach from an editor, and clear of the close button above it.
    private var rail: some View {
        VStack(spacing: 6) {
            iconButton(session.running ? "stop.fill" : "play.fill",
                       help: (session.running ? "Stop" : "Start") + " \u{00B7} \u{2303}\u{2325}S", active: true) {
                Task { await session.toggle() }
            }
            iconButton("text.alignleft", help: "Live transcript") { showTranscript.toggle() }
                .popover(isPresented: $showTranscript) { transcript }
            if session.running {
                iconButton("mic.slash", help: "Mute your mic (\u{2318}M)", active: session.muted) { session.toggleMute() }
            }
            iconButton("doc.on.clipboard", help: "Answer the question on the clipboard \u{00B7} \u{2303}\u{2325}V") {
                Task { await session.askFromClipboard() }
            }
            iconButton("camera.viewfinder", help: "Answer what the front window shows \u{00B7} \u{2303}\u{2325}W. Shift-click or \u{2303}\u{2325}\u{21E7}W adds this screen first, to answer several screens together.") {
                let add = NSEvent.modifierFlags.contains(.shift)
                Task { await session.askFromScreen(add: add) }
            }
            Spacer(minLength: 0)
            iconButton(session.collapsed ? "chevron.right" : "chevron.left",
                       help: (session.collapsed ? "Open the panel" : "Collapse the panel to this rail") + " \u{00B7} \u{2325}Space") {
                session.toggleCollapse()
            }
            .overlay(alignment: .topTrailing) {
                if session.answerWaiting { Circle().fill(Theme.tagOk).frame(width: 8, height: 8).offset(x: 3, y: -3) }
            }
            iconButton("gearshape", help: "Settings") { showSettings.toggle() }
                .popover(isPresented: $showSettings) { settings }
            dragHandle
        }
        .padding(.top, 34).padding(.bottom, 10).padding(.horizontal, 8)  // the top padding clears the close button
        .frame(width: 44).frame(maxHeight: .infinity)
        .background(Theme.barBackground.opacity(session.opacity))
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.strokeSecondary).frame(width: 1) }
    }

    /// The last button: press and drag it to move the panel, which is hard to grab anywhere else on black.
    private var dragHandle: some View {
        Image(systemName: "line.3.horizontal").font(.system(size: 13))
        .frame(width: 28, height: 26)
        .foregroundStyle(session.moving ? Theme.onSelected : Theme.textSecondary)
        .background(session.moving ? Theme.textSecondary : Theme.controlFill).clipShape(Theme.radius6)
        .overlay(Theme.radius6.stroke(session.moving ? Theme.textSecondary : Theme.controlStroke, lineWidth: 1))
        .help("Drag to move the panel, or press \u{2325}M and use the arrow keys (Shift for bigger steps, Option with the arrows to resize, Esc to stop)")
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in moveWindow() }
            .onEnded { _ in grab = nil })
    }

    /// Moves the panel by how far the mouse has gone since the press, on screen coordinates so the moving window does not skew it.
    private func moveWindow() {
        guard let window = NSApp.windows.first(where: { $0.title == "Huddle Helper" }) else { return }
        let mouse = NSEvent.mouseLocation
        let start = grab ?? DragStart(mouse: mouse, origin: window.frame.origin)
        grab = start
        window.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y))
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 8) {
            if session.running {
                tag(session.muted ? "MIC MUTED" : "LIVE", session.muted ? Theme.textSecondary : Theme.tagLive)
            }
            if session.hideFromShare { tag("HIDDEN", Theme.tagOk, icon: "eye.slash") }
            ticker.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                Button { session.bumpText(-0.1) } label: { Text("A−").font(inter(12, .semibold)) }
                    .buttonStyle(.plain).help("Smaller text")
                Button { session.bumpText(0.1) } label: { Text("A+").font(inter(12, .semibold)) }
                    .buttonStyle(.plain).help("Larger text")
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(Theme.controlFill).clipShape(Theme.radius6)
            .overlay(Theme.radius6.stroke(Theme.controlStroke, lineWidth: 1))
            Circle().fill(healthColor).frame(width: 8, height: 8).help(healthHelp)
        }
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.barBackground.opacity(session.opacity))
        .overlay(alignment: .bottom) { hairline }
    }

    @ViewBuilder private var ticker: some View {
        if session.summarizing {
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Writing summary…") }.font(inter(12))
        } else if !session.running, let url = session.notesURL {
            Link(destination: url) { Text("Notes saved: \(url.lastPathComponent)").font(inter(12)).underline().foregroundStyle(Theme.textLink) }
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
        return session.chatReady ? Theme.tagOk : Theme.strokeTertiary
    }

    private var healthHelp: String {
        if !session.running { return "Not listening" }
        if let notice = session.notice { return notice }
        return session.chatReady ? "Claude and Whisper are ready" : "Claude is starting"
    }

    @ViewBuilder private func tag(_ text: String, _ color: Color, icon: String? = nil) -> some View {
        if scheme == .dark {  // no filled blocks on black: a coloured dot or icon beside the word
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
                else { Circle().fill(color).frame(width: 7, height: 7) }
                Text(text)
            }
            .font(Theme.bodyXSSemiBold).foregroundStyle(icon == nil ? Theme.textPrimary : color)
        } else {
            HStack(spacing: 3) {
                if let icon { Image(systemName: icon).font(.system(size: 9, weight: .semibold)) }
                Text(text)
            }
            .font(Theme.body2XSSemiBold).foregroundStyle(Theme.onBrand)
            .padding(.vertical, 2).padding(.horizontal, 6)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private func iconButton(_ symbol: String, help: String, active: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13))
                .frame(width: 28, height: 26)
                .foregroundStyle(active ? Theme.onSelected : Theme.textSecondary)
                .background(active ? Theme.textSecondary : Theme.controlFill)
                .clipShape(Theme.radius6)
                .overlay(Theme.radius6.stroke(active ? Theme.textSecondary : Theme.controlStroke, lineWidth: 1))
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

    /// Offered under a big build task: the build order and the questions to ask, without leaving the card.
    private func planStrip(_ card: AnswerCard) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "list.bullet.clipboard").font(.system(size: 16)).foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("This looks like a build task").font(inter(13, .semibold))
                Text("Work through it step by step, with the questions to ask.").font(inter(12)).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            Button("Not now") { session.dismissPlan(card.id) }.buttonStyle(Theme.SecondaryButtonStyle(isLoading: false))
            Button("Start live coding  \u{2303}\u{2325}K") { Task { await session.startLiveCoding() } }
                .buttonStyle(Theme.PrimaryButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.suggestionBackground)
        .overlay(alignment: .top) { Rectangle().fill(Theme.suggestionBorder).frame(height: 1) }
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
            if card.text.hasPrefix("Claude failed") || (parts.keyPoints.isEmpty && parts.script.isEmpty && parts.code == nil) {
                message(card.text.isEmpty ? "No answer" : card.text)
            } else if parts.script.isEmpty {
                // only bullets (no Say it), so they get the middle column
                HStack { Spacer(minLength: 0); bullets(parts.keyPoints, size: 16).frame(maxWidth: 640); Spacer(minLength: 0) }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    if let code = parts.code {  // a coding question: the solution takes the key points' place
                        codeCard(code).frame(minWidth: 280, idealWidth: 400, maxWidth: 400)
                            .frame(maxHeight: .infinity, alignment: .top).background(layer)
                    } else {
                        keyPoints(parts.keyPoints).padding(10).frame(width: 210, alignment: .topLeading)
                            .frame(maxHeight: .infinity, alignment: .top).background(layer)
                    }
                    script(parts).padding(6).frame(maxHeight: .infinity, alignment: .top).background(layer)
                        .frame(maxWidth: 560).frame(maxWidth: .infinity)  // centred between two equal columns
                    meta(card, parts).frame(width: 170, alignment: .topTrailing)
                }
            }
        }
    }

    private func codeCard(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Code \u{00B7} JavaScript").font(inter(11)).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
                Button { copyCode() } label: { Label("Copy \u{00B7} K", systemImage: "doc.on.doc") }
                    .buttonStyle(.plain).font(inter(11)).foregroundStyle(Theme.textSecondary)
            }
            ScrollView([.vertical, .horizontal]) {
                Text(code).font(.system(size: 12 * session.textScale, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary).textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
            }
        }
        .padding(10)
    }

    private func keyPoints(_ points: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Key points").font(inter(11)).foregroundStyle(Theme.textSecondary)
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                (Text("\(index + 1) \u{00B7} ").foregroundStyle(Theme.textDim) + Text(point).foregroundStyle(Theme.textSecondary))
                    .font(inter(13)).fixedSize(horizontal: false, vertical: true)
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

    /// The narrow column to read from. The sentence you are on is bold on a soft tint and the rest is dimmer;
    /// the down and up arrow keys or a click move along it.
    private func script(_ parts: AnswerParts) -> some View {
        let current = min(session.currentLine, max(parts.script.count - 1, 0))
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(parts.script.enumerated()), id: \.offset) { index, sentence in
                        let on = index == current
                        Text(sentence)
                            .font(inter(on ? 20 : 17, on ? .semibold : .regular))
                            .foregroundStyle(on ? Theme.textPrimary : Theme.textDim)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(on ? Theme.highlight : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { session.setLine(index) }
                            .id(index)
                    }
                }.textSelection(.enabled)
            }
            .onChange(of: current) { _, line in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(line, anchor: .center) } }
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
            if card.isPlan {
                Text("Working on it in the background. Spoken questions are still answered.")
                    .font(inter(12)).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func message(_ text: String) -> some View {
        Text(text).font(inter(14)).foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center).textSelection(.enabled)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copyCode() {
        guard let code = session.shown?.parts.code else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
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
                // fade the right edge so a chip that runs on under the Ask field does not look cut off
                .mask(HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 28)
                })
            }
            TextField("", text: $session.question)
                .textFieldStyle(Theme.TextFieldStyle(placeholder: "Ask\u{2026}", isEmpty: session.question.isEmpty,
                                                     focused: askFocused))
                .focused($askFocused)
                .frame(width: 170)
                .onSubmit { Task { await session.explain() } }
            Button("Explain") { Task { await session.explain() } }
                .buttonStyle(Theme.SecondaryButtonStyle(isLoading: session.explaining))
                .disabled(session.explaining)
            if !session.tray.isEmpty { trayChip }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.barBackground.opacity(session.opacity))
        .overlay(alignment: .top) { hairline }
    }

    private func chip(_ index: Int, _ card: AnswerCard) -> some View {
        let selected = card.id == session.shown?.id
        let question = card.question.count > 24 ? String(card.question.prefix(24)) + "\u{2026}" : card.question
        return Button { session.select(card.id) } label: {
            Text(index == 0 ? "1 \u{00B7} Now" : "\(index + 1) \u{00B7} \(question)")
                .font(inter(12, selected ? .semibold : .regular)).lineLimit(1)
                .foregroundStyle(selected ? Theme.onSelected : Theme.textSecondary)
                .padding(.vertical, 4).padding(.horizontal, 11)
                .background(selected ? Theme.selectedFill : Theme.controlFill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? Theme.selectedFill : Theme.controlStroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// Screens waiting to be answered together; a click empties the tray.
    private var trayChip: some View {
        let n = session.tray.count
        return Button { session.clearTray() } label: {
            HStack(spacing: 5) {
                Text("\(n) screen\(n == 1 ? "" : "s")")
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .font(inter(12, .semibold)).foregroundStyle(Theme.textPrimary)
            .padding(.vertical, 4).padding(.horizontal, 11)
            .background(Theme.controlFill)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.controlStroke, lineWidth: 1))
        }
        .buttonStyle(.plain).help("Waiting to be answered together. Click to clear.")
    }

    // MARK: Popovers

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Toggle("Use repo knowledge", isOn: $session.useRepoKnowledge)
                let repos = RepoKnowledge.repos()
                Text(repos.isEmpty ? "No notes found in huddle-notes/repo-knowledge" : repos.joined(separator: ", "))
                    .font(Theme.bodyXSRegular).foregroundStyle(Theme.textSecondary)
            }
            Toggle("Auto-answer", isOn: $session.autoAnswer)
            Toggle("Hide from share", isOn: $session.hideFromShare)
            Picker("Look", selection: $session.look) {
                ForEach(Look.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 2) {
                Text("See-through \u{00B7} \(Int((1 - session.opacity) * 100))%").font(Theme.bodyXSRegular)
                Slider(value: $session.opacity, in: 0.4...1)
            }
            Text("Keys when this panel is focused: \u{2193} \u{2191} move along the script, \u{2190} \u{2192} browse answers, 1\u{2013}9 pick, N newest, P pin, C copy the script, K copy the code, H hide. Anywhere: \u{2303}\u{2325}S start or stop, \u{2303}\u{2325}E explain, \u{2303}\u{2325}V answer the copied question, \u{2303}\u{2325}W answer the front window (add \u{21E7} to collect screens first), \u{2303}\u{2325}K start live coding on a build the card offers (during a task: \u{2303}\u{2325}] done, next, \u{2303}\u{2325}[ back, \u{2303}\u{2325}W check my code, \u{2303}\u{2325}\u{21E7}W add a screen), \u{2318}M mute mic, \u{2325}Space collapse the panel to its rail, press again to open it, \u{2325}M move the panel with the arrow keys (Shift for bigger steps, Option with the arrows to resize it, Esc to stop).")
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

private struct DragStart { let mouse: NSPoint; let origin: NSPoint }
