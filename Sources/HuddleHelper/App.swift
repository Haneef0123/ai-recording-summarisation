import AppKit
import Carbon
import SwiftUI

private var hotKeyHandler: ((UInt32) -> Void)?
private var hotKeyReleased: ((UInt32) -> Void)?

@main
@MainActor
enum Main {
    static func main() {
        if let seconds = value(of: "--headless").flatMap(Double.init) {
            runHeadless(seconds)
        } else {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.run()
        }
    }

    private static func value(of flag: String) -> String? {
        let args = CommandLine.arguments
        return args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }

    // Test mode: no window, output on stdout, exits when done.
    private static func runHeadless(_ seconds: Double) {
        setlinebuf(stdout)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)  // no dock icon, but macOS can still show permission prompts
        Task { @MainActor in
            let session = Session()
            if let file = value(of: "--transcript-file") {
                do { try session.load(transcriptFile: file) } catch { fputs("\(error)\n", stderr); exit(1) }
            } else {
                session.onLine = { print("[\(Notes.ist($0.start, "HH:mm:ss")) IST] \($0.speaker.rawValue): \($0.text)") }
                await session.start()
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                await session.stop()
            }
            session.question = value(of: "--question") ?? ""
            let clock = ContinuousClock()
            let explainTime = await clock.measure { await session.explain() }
            print("EXPLAIN:\n\(session.answer)")
            fputs("explain took \(explainTime)\n", stderr)
            let summaryTime = await clock.measure { await session.finish() }
            print("NOTES: \(session.notesURL?.path ?? "not written")")
            fputs("summary took \(summaryTime)\n", stderr)
            print("HEADLESS DONE \(session.lines.count) lines")
            exit(0)
        }
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let session = Session()
    private var panel: NSPanel!
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let toggleItem = NSMenuItem(title: "", action: #selector(toggle), keyEquivalent: "s")
    private var panelDocked = false
    private var panelCollapsed = false
    private var moveKeys: [EventHotKeyRef] = []
    private var repeatTask: Task<Void, Never>?
    private var expandedFrame: NSRect?  // the panel's frame before it was collapsed to its rail
    private var barFrame: NSRect?  // where the bar was before a task moved it to the right-hand column

    /// The smallest the bar and the task column may be; kept here because the window's own minSize did not hold for key resizing.
    static let barMinSize = NSSize(width: 720, height: 300)
    static let dockMinSize = NSSize(width: 424, height: 400)

    /// The right-hand column for a task: full height of the usable screen, on its right edge.
    static func dockFrame(in area: NSRect, width: CGFloat = 454) -> NSRect {  // 410 for the task plus the 44 rail
        NSRect(x: area.maxX - width - 12, y: area.minY + 12, width: width, height: max(400, area.height - 24))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 340),
                        styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow, .fullSizeContentView],
                        backing: .buffered, defer: false)
        panel.title = "Huddle Helper"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true  // the bar's own background shows through to the panel
        panel.minSize = Self.barMinSize
        panel.isOpaque = false  // the panel's background can be see-through; its text stays solid
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false  // closing only hides it
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        let hosting = NSHostingView(rootView: PanelView(session: session))
        hosting.sizingOptions = []  // the window size is ours (strip or full), not SwiftUI's minimum
        panel.contentView = hosting
        // top centre of the screen, close to the webcam
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: area.midX - panel.frame.width / 2, y: area.maxY - 24))
        } else { panel.center() }
        setUpMenu()
        track()
        // popovers and hover hints open as new windows: give each the same share setting as it first draws
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                ShareHiding.apply(window, hide: self.session.hideFromShare, panel: self.panel)
            }
        }

        // Ctrl+Option+S toggles Start/Stop, Ctrl+Option+E runs Explain
        hotKeyHandler = { id in Task { @MainActor in
            switch id {
            case 1: await self.session.toggle()
            case 3: self.session.toggleMute()
            case 4: await self.session.askFromClipboard()
            case 5: await self.session.askFromScreen()
            case 6: await self.session.askFromScreen(add: true)
            case 7: await self.session.startLiveCoding()
            case 8: self.session.nextStep()
            case 9: self.session.previousStep()
            case 10: self.session.toggleCollapse()
            case 11: self.session.toggleMove()
            case 12...19, 21...28: self.press(id)
            case 20: self.session.setMoving(false)
            default: await self.session.explain()
            }
        } }
        register(kVK_ANSI_S, id: 1)
        register(kVK_ANSI_E, id: 2)
        register(kVK_ANSI_M, id: 3, modifiers: cmdKey)  // Command+M mutes the mic (it takes Minimize from every app while this runs)
        register(kVK_ANSI_V, id: 4)  // Ctrl+Option+V answers the question on the clipboard
        register(kVK_ANSI_W, id: 5)  // Ctrl+Option+W answers what the front window shows
        register(kVK_ANSI_K, id: 7)  // Ctrl+Option+K starts live coding on the build the card is offering
        register(kVK_ANSI_RightBracket, id: 8)  // Ctrl+Option+] is Done, next
        register(kVK_ANSI_LeftBracket, id: 9)  // Ctrl+Option+[ goes back a step
        register(kVK_Space, id: 10, modifiers: optionKey)  // Option+Space collapses the panel to its rail, and opens it again
        register(kVK_ANSI_M, id: 11, modifiers: optionKey)  // Option+M starts and ends move mode, where the arrow keys move the panel (it takes the µ that Option+M types)
        register(kVK_ANSI_W, id: 6, modifiers: controlKey | optionKey | shiftKey)  // plus Shift only adds the screen to the tray
        // a held hotkey sends no repeats, so the arrows repeat themselves between the press and the release
        hotKeyReleased = { _ in Task { @MainActor in self.repeatTask?.cancel() } }
        var spec = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                    EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) { hotKeyReleased?(id.id) } else { hotKeyHandler?(id.id) }
            return noErr
        }, 2, &spec, nil, nil)
    }

    private func setUpMenu() {
        toggleItem.keyEquivalentModifierMask = [.control, .option]  // hint only, the real shortcut is the Carbon one
        let open = NSMenuItem(title: "Open Huddle Helper", action: #selector(openPanel), keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit Huddle Helper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let menu = NSMenu()
        for item in [toggleItem, open] { item.target = self; menu.addItem(item) }
        menu.addItem(.separator())
        quit.target = NSApp
        menu.addItem(quit)
        menu.delegate = self
        statusItem.menu = menu
    }

    @objc private func toggle() { Task { await session.toggle() } }

    @objc private func openPanel() {
        session.collapsed = false
        session.setMoving(false)
        NSApp.activate(ignoringOtherApps: true)  // so the question field can take keyboard input
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    // Re-arms itself on every change of session.running, so the icon and menu title never need polling.
    private func track() {
        withObservationTracking { refresh() } onChange: { Task { @MainActor in self.track() } }
    }

    /// A task moves the panel to a column on the right edge, and the bar comes back where it was when the task ends.
    private func applyDock() {
        let docked = session.task != nil
        guard docked != panelDocked else { return }
        panelDocked = docked
        if docked {
            barFrame = panel.frame
            panel.minSize = Self.dockMinSize
            if let area = (panel.screen ?? NSScreen.main)?.visibleFrame {
                panel.setFrame(Self.dockFrame(in: area), display: true, animate: true)
            }
        } else {
            panel.minSize = Self.barMinSize
            if let frame = barFrame { panel.setFrame(frame, display: true, animate: true) }
        }
    }

    /// Collapsing shrinks the panel to its rail, keeping its left edge and top; opening puts the old frame back.
    private func applyCollapse() {
        guard session.collapsed != panelCollapsed else { return }
        panelCollapsed = session.collapsed
        if panelCollapsed {
            expandedFrame = panel.frame
            panel.minSize = NSSize(width: 44, height: 150)
            let f = panel.frame
            panel.setFrame(NSRect(x: f.minX, y: f.maxY - 300, width: 44, height: 300), display: true, animate: true)
        } else {
            panel.minSize = panelDocked ? Self.dockMinSize : Self.barMinSize
            if let size = expandedFrame?.size {  // keep the strip's left edge and top, as collapsing did
                let f = panel.frame
                panel.setFrame(NSRect(x: f.minX, y: f.maxY - size.height, width: size.width, height: size.height), display: true, animate: true)
            }
        }
    }

    private func refresh() {
        applyMove()
        applyCollapse()  // before the dock, so a task that starts or ends while collapsed docks from the open frame
        applyDock()
        panel.sharingType = session.hideFromShare ? .none : .readOnly
        for window in NSApp.windows { ShareHiding.apply(window, hide: session.hideFromShare, panel: panel) }
        panel.appearance = session.look == .system ? nil : NSAppearance(named: session.look == .dark ? .darkAqua : .aqua)
        let on = session.running
        let muted = on && session.muted
        toggleItem.title = on ? "Stop Listening" : "Start Listening"
        let label = muted ? "Huddle Helper is listening, mic muted"
            : on ? "Huddle Helper is listening" : "Huddle Helper is idle"
        // template symbols follow the menu bar's light/dark tint, so "listening" is only a filled shape, no colour
        statusItem.button?.image = NSImage(systemSymbolName: muted ? "waveform.slash" : on ? "waveform.circle.fill" : "waveform",
                                           accessibilityDescription: label)
    }

    func menuWillOpen(_ menu: NSMenu) { refresh() }

    @discardableResult
    private func register(_ key: Int, id: UInt32, modifiers: Int = controlKey | optionKey) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(key), UInt32(modifiers),
                            EventHotKeyID(signature: OSType(0x4848_4C50), id: id),
                            GetApplicationEventTarget(), 0, &ref)
        return ref
    }

    /// The panel moved by `dx`, `dy` (up is positive). Like a mouse drag it may go past the sides and the bottom, but at least
    /// `keep` points stay in view (the rail) so it can always be found, and it stays under the menu bar.
    static func nudged(_ frame: NSRect, dx: CGFloat, dy: CGFloat, in area: NSRect, keep: CGFloat = 44) -> NSRect {
        var f = frame
        f.origin.x = min(max(f.origin.x + dx, area.minX - (f.width - keep)), area.maxX - keep)
        f.origin.y = min(max(f.origin.y + dy, area.minY - (f.height - keep)), area.maxY - f.height)
        return f
    }

    /// Plain arrows move 20 points, with Shift 100. Ids 12 to 15 are left, right, up, down; 16 to 19 the same with Shift.
    private func nudge(_ id: UInt32) {
        let area = NSScreen.screens.map(\.visibleFrame).reduce(NSRect.null) { $0.union($1) }  // all screens, so it can cross to another
        guard session.moving, !area.isNull else { return }
        let step: CGFloat = id >= 16 ? 100 : 20
        let (dx, dy): (CGFloat, CGFloat) = switch (id - 12) % 4 {
        case 0: (-step, 0)
        case 1: (step, 0)
        case 2: (0, step)
        default: (0, -step)
        }
        panel.setFrame(Self.nudged(panel.frame, dx: dx, dy: dy, in: area), display: true)
        session.keepMoving()
    }

    /// The panel resized by `dw`, `dh` (taller and wider are positive), keeping its left edge and top, within `min` and `max`.
    static func resized(_ frame: NSRect, dw: CGFloat, dh: CGFloat, min minSize: NSSize, max maxSize: NSSize) -> NSRect {
        let w = Swift.min(Swift.max(frame.width + dw, minSize.width), maxSize.width)
        let h = Swift.min(Swift.max(frame.height + dh, minSize.height), maxSize.height)
        return NSRect(x: frame.minX, y: frame.maxY - h, width: w, height: h)
    }

    /// Option with the arrows: ids 21 to 24 are narrower, wider, shorter, taller (down grows it, as the top stays put); 25 to 28 the same with Shift (a bigger step).
    private func resize(_ id: UInt32) {
        guard session.moving, !session.collapsed, let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let step: CGFloat = id >= 25 ? 100 : 20
        let (dw, dh): (CGFloat, CGFloat) = switch (id - 21) % 4 {
        case 0: (-step, 0)
        case 1: (step, 0)
        case 2: (0, -step)
        default: (0, step)
        }
        let all = NSScreen.screens.map(\.visibleFrame).reduce(NSRect.null) { $0.union($1) }
        let grown = Self.resized(panel.frame, dw: dw, dh: dh, min: session.task == nil ? Self.barMinSize : Self.dockMinSize, max: area.size)
        panel.setFrame(Self.nudged(grown, dx: 0, dy: 0, in: all), display: true)  // growing must not push the rail off the screen
        session.keepMoving()
    }

    /// One step now; a key still held after a third of a second keeps stepping until it is released (or 4 seconds, if a release is lost).
    private func press(_ id: UInt32) {
        let shifted = (16...19).contains(id) || id >= 25
        if id >= 21 { resize(id) } else { nudge(id) }
        repeatTask?.cancel()
        repeatTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            let interval: UInt64 = shifted ? 120_000_000 : 30_000_000
            let end = Date().addingTimeInterval(4)
            while !Task.isCancelled, session.moving, Date() < end {
                if id >= 21 { resize(id) } else { nudge(id) }
                try? await Task.sleep(nanoseconds: interval)
            }
        }
    }

    /// The arrow keys and Esc are taken only while move mode is on.
    private func applyMove() {
        if session.moving, moveKeys.isEmpty {
            for (i, key) in [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].enumerated() {
                if let r = register(key, id: UInt32(12 + i), modifiers: 0) { moveKeys.append(r) }
                if let r = register(key, id: UInt32(16 + i), modifiers: shiftKey) { moveKeys.append(r) }
                if let r = register(key, id: UInt32(21 + i), modifiers: optionKey) { moveKeys.append(r) }
                if let r = register(key, id: UInt32(25 + i), modifiers: optionKey | shiftKey) { moveKeys.append(r) }
            }
            if let r = register(kVK_Escape, id: 20, modifiers: 0) { moveKeys.append(r) }
        } else if !session.moving, !moveKeys.isEmpty {
            moveKeys.forEach { UnregisterEventHotKey($0) }
            moveKeys = []
            repeatTask?.cancel()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Quitting mid-call stops the capture, kills whisper-server and still writes the notes.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard session.running else { return .terminateNow }
        Task {
            await session.toggle()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
