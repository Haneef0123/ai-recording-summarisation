import AppKit
import XCTest
@testable import HuddleHelper

@MainActor
final class ShareHidingTests: XCTestCase {
    private final class FakeMenuWindow: NSWindow {}

    private func window() -> NSWindow {
        NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
    }

    func testOtherWindowsFollowTheSwitchButThePanelAndMenusAreLeftAlone() {
        let panel = window(), popover = window()
        let menu = FakeMenuWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        for w in [panel, popover, menu] { ShareHiding.apply(w, hide: true, panel: panel) }
        XCTAssertEqual(popover.sharingType, .none)
        XCTAssertEqual(panel.sharingType, .readOnly)  // the panel has its own line in AppDelegate
        XCTAssertEqual(menu.sharingType, .readOnly)

        ShareHiding.apply(popover, hide: false, panel: panel)
        XCTAssertEqual(popover.sharingType, .readOnly)
    }
}
