import XCTest
@testable import HuddleHelper

@MainActor
final class MoveTests: XCTestCase {
    private let area = NSRect(x: 0, y: 24, width: 1440, height: 876)
    private let panel = NSRect(x: 400, y: 500, width: 1000, height: 340)

    func testArrowsMoveInTheirOwnDirection() {
        XCTAssertEqual(AppDelegate.nudged(panel, dx: -20, dy: 0, in: area).origin, NSPoint(x: 380, y: 500))
        XCTAssertEqual(AppDelegate.nudged(panel, dx: 0, dy: -100, in: area).origin, NSPoint(x: 400, y: 400))
        XCTAssertEqual(AppDelegate.nudged(panel, dx: 0, dy: 20, in: area).origin, NSPoint(x: 400, y: 520))
    }

    func testThePanelMayGoPastTheEdgesButTheRailStaysInView() {
        XCTAssertEqual(AppDelegate.nudged(panel, dx: 2000, dy: 0, in: area).origin.x, 1440 - 44)
        XCTAssertEqual(AppDelegate.nudged(panel, dx: -2000, dy: 0, in: area).origin.x, 0 - (1000 - 44))
        XCTAssertEqual(AppDelegate.nudged(panel, dx: 0, dy: -2000, in: area).origin.y, 24 - (340 - 44))
    }

    func testThePanelStaysUnderTheMenuBar() {
        XCTAssertEqual(AppDelegate.nudged(panel, dx: 0, dy: 500, in: area).maxY, 900)
    }

    func testATallPanelDoesNotJump() {
        let tall = NSRect(x: 100, y: 24, width: 454, height: 876)
        XCTAssertEqual(AppDelegate.nudged(tall, dx: 0, dy: 20, in: area).origin.y, 24)
    }

    func testMoveModeTogglesAndEnds() {
        let s = Session()
        XCTAssertFalse(s.moving)
        s.toggleMove()
        XCTAssertTrue(s.moving)
        s.toggleMove()
        XCTAssertFalse(s.moving)
        s.setMoving(true)
        s.setMoving(false)
        XCTAssertFalse(s.moving)
    }

    func testResizeKeepsTheLeftEdgeAndTopAndStaysWithinTheLimits() {
        let min = NSSize(width: 720, height: 300), max = NSSize(width: 1440, height: 876)
        let wider = AppDelegate.resized(panel, dw: 20, dh: 20, min: min, max: max)
        XCTAssertEqual(wider.origin.x, 400)
        XCTAssertEqual(wider.maxY, panel.maxY, "the top stays")
        XCTAssertEqual(wider.size, NSSize(width: 1020, height: 360))
        XCTAssertEqual(AppDelegate.resized(panel, dw: -2000, dh: -2000, min: min, max: max).size, min)
        XCTAssertEqual(AppDelegate.resized(panel, dw: 5000, dh: 5000, min: min, max: max).size, max)
    }
}
