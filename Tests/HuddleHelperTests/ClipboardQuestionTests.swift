import XCTest
@testable import HuddleHelper

@MainActor
final class ClipboardQuestionTests: XCTestCase {
    func testCopiedTextIsTrimmedAndCapped() {
        XCTAssertEqual(Session.clipboardQuestion("  \n What is a closure?\n "), "What is a closure?")
        XCTAssertEqual(Session.clipboardQuestion(String(repeating: "x", count: 5000))?.count, 4000)
    }

    func testNothingCopiedMeansNoQuestion() {
        XCTAssertNil(Session.clipboardQuestion(nil))
        XCTAssertNil(Session.clipboardQuestion(" \n\t "))
    }

    func testAnEmptyCallWithNothingTypedStillSaysSo() async {
        let session = Session()
        await session.explain()
        XCTAssertEqual(session.answer, "Nothing transcribed yet.")
        XCTAssertTrue(session.cards.isEmpty)
    }
}
