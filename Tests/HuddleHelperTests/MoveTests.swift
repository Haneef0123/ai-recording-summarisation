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
}
