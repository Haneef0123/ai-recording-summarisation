import AppKit
import SwiftUI
import XCTest
@testable import HuddleHelper

/// Renders the panel to PNGs (no screen recording needed). Skipped unless HH_SNAPSHOT_DIR is set.
final class PanelSnapshotTests: XCTestCase {
    @MainActor
    func testPanelSnapshots() throws {
        guard let dir = ProcessInfo.processInfo.environment["HH_SNAPSHOT_DIR"] else {
            throw XCTSkip("HH_SNAPSHOT_DIR not set")
        }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let transcript = FileManager.default.temporaryDirectory
            .appendingPathComponent("hh-snapshot-call-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: transcript) }
        try Self.transcriptText.write(to: transcript, atomically: true, encoding: .utf8)

        // (a) idle-empty
        let idle = Session()

        // (b) listening
        let listening = Session()
        try listening.load(transcriptFile: transcript.path)
        listening.running = true

        // (c) answered
        let answered = Session()
        try answered.load(transcriptFile: transcript.path)
        answered.answer = "\n\n" + """
            - The **option chain LTP** is the last traded price for the nearest expiry.
            - It streams from the websocket in `src/core/services/LiveData/index.ts`, one tick per second.
            - The snapshot endpoint renders first on load, so the LTP can show a stale value until the websocket connects and the ticker takes over.
            - The cache layer holds the last snapshot until the websocket connects and then the LTP starts ticking live for every strike.
            The live data service pulls the LTP every second from the websocket so the value stays fresh while the call is running and the option chain keeps updating throughout the session.
            """
        answered.notesURL = URL(fileURLWithPath: "/tmp/HuddleHelper-test/2026-11-17 174436.md")

        // (d) answered-short
        let answeredShort = Session()
        try answeredShort.load(transcriptFile: transcript.path)
        answeredShort.answer = "**LTP** means last traded price."
        answeredShort.notesURL = URL(fileURLWithPath: "/tmp/HuddleHelper-test/2026-11-17 174436.md")

        let states: [(String, Session)] = [("idle-empty", idle), ("listening", listening), ("answered", answered), ("answered-short", answeredShort)]
        for (name, session) in states {
            try render(session, appearance: .aqua, to: "\(dir)/\(name)-light.png")
            try render(session, appearance: .darkAqua, to: "\(dir)/\(name)-dark.png")
        }
    }

    @MainActor
    private func render(_ session: Session, appearance: NSAppearance.Name, to path: String) throws {
        let view = NSHostingView(rootView: PanelView(session: session))
        view.frame = NSRect(x: 0, y: 0, width: 420, height: 560)
        view.appearance = NSAppearance(named: appearance)

        let window = NSWindow(contentRect: view.frame, styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()

        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw XCTSkip("bitmapImageRepForCachingDisplay returned nil for \(path)")
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw XCTSkip("PNG representation failed for \(path)")
        }
        try data.write(to: URL(fileURLWithPath: path))
    }

    private static let transcriptText = """
        Them: so we need to look at the option chain LTP and see where the premium is
        Me: the option chain LTP, got it
        Them: the live data service pulls the LTP every second from the websocket
        Them: the snapshot endpoint is what we render first on load, so the LTP can show a stale value until the websocket connects and the ticker takes over
        Me: is the stale value because of the cache layer holding the last snapshot
        Them: exactly, the cache holds the last snapshot until the websocket connects and then the LTP starts ticking live
        Them: check src/core/services/LiveData/index.ts to see how the snapshot and the ticker merge
        Me: okay I will check that file now
        """
}
