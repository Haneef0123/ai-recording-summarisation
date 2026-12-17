import XCTest
@testable import HuddleHelper

@MainActor
final class CollapseTests: XCTestCase {
    func testOnlyTheShortcutCollapsesAndOpens() {
        let s = Session()
        XCTAssertFalse(s.collapsed)
        s.toggleCollapse()
        XCTAssertTrue(s.collapsed)
        s.toggleCollapse()
        XCTAssertFalse(s.collapsed)
    }

    func testTheDotShowsOnlyForAnAnswerThatArrivedWhileCollapsed() {
        let s = Session()
        s.cards = [AnswerCard(time: Date(), question: "Q1")]
        s.toggleCollapse()
        XCTAssertFalse(s.answerWaiting, "the newest answer was already seen when it collapsed")
        s.cards.append(AnswerCard(time: Date(), question: "Q2"))
        XCTAssertTrue(s.answerWaiting)
        s.toggleCollapse()
        XCTAssertFalse(s.answerWaiting, "open again, so nothing is waiting")
    }
}
