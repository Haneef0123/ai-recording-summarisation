import XCTest
@testable import HuddleHelper

@MainActor
final class WindowShotTests: XCTestCase {
    private func window(_ id: Int, pid: Int32, layer: Int = 0, w: Double = 900, h: Double = 600, alpha: Double = 1) -> [String: Any] {
        ["kCGWindowNumber": id, "kCGWindowOwnerPID": pid, "kCGWindowLayer": layer, "kCGWindowAlpha": alpha,
         "kCGWindowBounds": ["X": 0, "Y": 0, "Width": w, "Height": h] as [String: Any]]
    }

    func testPicksTheFirstNormalBigWindowOfAnotherApp() {
        let list = [window(1, pid: 100),                    // ours
                    window(2, pid: 200, layer: 25),          // a menu or overlay
                    window(3, pid: 200, w: 120, h: 80),      // too small
                    window(4, pid: 200, alpha: 0),           // invisible
                    window(5, pid: 300),                     // the one
                    window(6, pid: 400)]
        XCTAssertEqual(WindowShot.frontWindowID(in: list, excluding: 100), 5)
    }

    func testNoOtherWindowMeansNil() {
        XCTAssertNil(WindowShot.frontWindowID(in: [window(1, pid: 100)], excluding: 100))
        XCTAssertNil(WindowShot.frontWindowID(in: [], excluding: 100))
    }

    func testChatSendsOneImageBlockPerScreenAndNoneForText() async throws {
        let script = #"while IFS= read -r line; do n=$(printf '%s' "$line" | grep -o '"type":"image"' | wc -l | tr -d ' '); printf '{"type":"result","is_error":false,"result":"images %s"}\n' $n; done"#
        let chat = ClaudeChat(executable: "/bin/sh", arguments: ["-c", script], cwd: NSTemporaryDirectory(),
                              environment: ProcessInfo.processInfo.environment, timeout: 5)
        try chat.start()
        let plain = try await chat.ask("hello")
        let one = try await chat.ask("read this", images: [Data([1, 2, 3])])
        let three = try await chat.ask("read these", images: [Data([1]), Data([2]), Data([3])])
        XCTAssertEqual([plain, one, three], ["images 0", "images 1", "images 3"])
        chat.stop()
    }

    func testTheTrayHoldsSixScreensAndClears() {
        let session = Session()
        for i in 0..<Session.trayLimit { XCTAssertTrue(session.addToTray(Data([UInt8(i)]))) }
        XCTAssertFalse(session.addToTray(Data([9])))  // full
        XCTAssertEqual(session.tray.count, Session.trayLimit)
        session.clearTray()
        XCTAssertTrue(session.tray.isEmpty)
        XCTAssertTrue(session.addToTray(Data([1])))
    }
}
