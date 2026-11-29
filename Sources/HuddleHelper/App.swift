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
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let session = Session()
    private var panel: NSPanel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                        styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow],
                        backing: .buffered, defer: false)
        panel.title = "Huddle Helper"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: PanelView(session: session))
        panel.backgroundColor = Theme.panelBackground
        panel.center()
        panel.orderFrontRegardless()  // shown without taking focus from the app in front

        // Ctrl+Option+S toggles Start/Stop, Ctrl+Option+E runs Explain
        hotKeyHandler = { id in Task { @MainActor in
            if id == 1 { await self.session.toggle() } else { await self.session.explain() }
        } }
        register(kVK_ANSI_S, id: 1)
        register(kVK_ANSI_E, id: 2)
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            hotKeyHandler?(id.id)
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func register(_ key: Int, id: UInt32) {
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: OSType(0x4848_4C50), id: id),
                            GetApplicationEventTarget(), 0, &ref)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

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
