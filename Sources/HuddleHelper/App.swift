import AppKit
import Carbon
import SwiftUI

private var hotKeyHandler: ((UInt32) -> Void)?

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
    private var panelCollapsed = false
    private var expandedHeight: CGFloat = 340  // what the bar returns to; follows any resize you made
    private static let stripHeight: CGFloat = 44
    private var panelDocked = false
    private var barFrame: NSRect?  // where the bar was before a task moved it to the right-hand column

    /// The right-hand column for a task: full height of the usable screen, on its right edge.
    static func dockFrame(in area: NSRect, width: CGFloat = 410) -> NSRect {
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
        panel.minSize = NSSize(width: 720, height: 240)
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
            default: await self.session.explain()
            }
        } }
        register(kVK_ANSI_S, id: 1)
        register(kVK_ANSI_E, id: 2)
        register(kVK_Space, id: 3, modifiers: optionKey)  // Option+Space mutes the mic
        register(kVK_ANSI_V, id: 4)  // Ctrl+Option+V answers the question on the clipboard
        register(kVK_ANSI_W, id: 5)  // Ctrl+Option+W answers what the front window shows
        register(kVK_ANSI_K, id: 7)  // Ctrl+Option+K starts live coding on the build the card is offering
        register(kVK_ANSI_RightBracket, id: 8)  // Ctrl+Option+] is Done, next
        register(kVK_ANSI_LeftBracket, id: 9)  // Ctrl+Option+[ goes back a step
        register(kVK_ANSI_W, id: 6, modifiers: controlKey | optionKey | shiftKey)  // plus Shift only adds the screen to the tray
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            hotKeyHandler?(id.id)
            return noErr
        }, 1, &spec, nil, nil)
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
        NSApp.activate(ignoringOtherApps: true)  // so the question field can take keyboard input
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    // Re-arms itself on every change of session.running, so the icon and menu title never need polling.
    private func track() {
        withObservationTracking { refresh() } onChange: { Task { @MainActor in self.track() } }
    }

    /// Shrinks the panel to a strip or restores it, keeping its top edge and width where they are.
    private func applyCollapse() {
        guard session.collapsed != panelCollapsed else { return }
        panelCollapsed = session.collapsed
        var frame = panel.frame
        let height: CGFloat
        if panelCollapsed {
            expandedHeight = frame.height
            height = Self.stripHeight
            panel.minSize.height = Self.stripHeight
        } else {
            height = expandedHeight
            panel.minSize.height = 240
        }
        frame.origin.y += frame.height - height
        frame.size.height = height
        panel.setFrame(frame, display: true, animate: true)
    }

    /// A task moves the panel to a column on the right edge, and the bar comes back where it was when the task ends.
    private func applyDock() {
        let docked = session.task != nil
        guard docked != panelDocked else { return }
        panelDocked = docked
        if docked {
            barFrame = panel.frame
            panel.minSize = NSSize(width: 380, height: 400)
            if let area = (panel.screen ?? NSScreen.main)?.visibleFrame {
                panel.setFrame(Self.dockFrame(in: area), display: true, animate: true)
            }
        } else {
            panel.minSize = NSSize(width: 720, height: 240)
            if let frame = barFrame { panel.setFrame(frame, display: true, animate: true) }
        }
    }

    private func refresh() {
        applyCollapse()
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

    private func register(_ key: Int, id: UInt32, modifiers: Int = controlKey | optionKey) {
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(key), UInt32(modifiers),
                            EventHotKeyID(signature: OSType(0x4848_4C50), id: id),
                            GetApplicationEventTarget(), 0, &ref)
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
