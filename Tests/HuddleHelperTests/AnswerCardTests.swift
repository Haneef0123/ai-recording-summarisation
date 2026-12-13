import XCTest
@testable import HuddleHelper

final class AnswerPartsTests: XCTestCase {
    func testSplitsKeyPointsAndScript() {
        let parts = AnswerParts.parse("""
            **Key points**
            - useMemo caches a value.
            - useCallback caches a function.

            **Say it**
            The main difference is what gets cached. I measure before adding either.
            """)
        XCTAssertEqual(parts.keyPoints, ["useMemo caches a value.", "useCallback caches a function."])
        XCTAssertEqual(parts.script, ["The main difference is what gets cached.", "I measure before adding either."])
    }

    func testRepoAnswerWithoutSayItIsAllPoints() {
        let parts = AnswerParts.parse("• The LTP streams from the websocket.\n• Check `LiveData/index.ts`.")
        XCTAssertEqual(parts.keyPoints, ["The LTP streams from the websocket.", "Check LiveData/index.ts."])
        XCTAssertTrue(parts.script.isEmpty)
    }

    func testSayItOnTheSameLineAndSpeakingTime() {
        let words = Array(repeating: "word", count: 75).joined(separator: " ") + "."
        let parts = AnswerParts.parse("**Say it:** \(words)")
        XCTAssertEqual(parts.script.count, 1)
        XCTAssertEqual(parts.speakSeconds, 30)  // 75 words at 150 a minute
    }

    func testCodeAnswerKeepsTheCodeAsWrittenAndSpeaksTheWalkThrough() {
        let parts = AnswerParts.parse("""
            **Code**
            ```javascript
            function debounce(fn, ms) {
              let t;
              return (...args) => { clearTimeout(t); t = setTimeout(() => fn(`${args}`), ms); };
            }
            ```

            **Say it**
            I keep a timer in a closure. Each call clears it and starts a new one.
            """)
        XCTAssertEqual(parts.code, """
            function debounce(fn, ms) {
              let t;
              return (...args) => { clearTimeout(t); t = setTimeout(() => fn(`${args}`), ms); };
            }
            """)
        XCTAssertTrue(parts.keyPoints.isEmpty)
        XCTAssertEqual(parts.script, ["I keep a timer in a closure.", "Each call clears it and starts a new one."])
    }

    func testAnswerWithoutAFenceHasNoCode() {
        XCTAssertNil(AnswerParts.parse("**Key points**\n- a\n\n**Say it**\nOne.").code)
    }

    func testEmptyTextHasNothing() {
        XCTAssertEqual(AnswerParts.parse(""), AnswerParts())
    }
}

@MainActor
final class CardSelectionTests: XCTestCase {
    private func session(_ count: Int) -> Session {
        let s = Session()
        s.cards = (1...count).map { AnswerCard(time: Date(), question: "Q\($0)") }
        return s
    }

    func testFollowsTheNewestAnswerByDefault() {
        let s = session(3)
        XCTAssertEqual(s.shown?.question, "Q3")
        XCTAssertNil(s.newerWaiting)
    }

    func testPickingAnOlderCardKeepsItAndReportsTheNewOne() {
        let s = session(3)
        s.select(s.cards[0].id)
        XCTAssertEqual(s.shown?.question, "Q1")
        s.cards.append(AnswerCard(time: Date(), question: "Q4"))
        XCTAssertEqual(s.shown?.question, "Q1")  // the new answer does not replace what you read
        XCTAssertEqual(s.newerWaiting?.question, "Q4")
        s.jumpToLatest()
        XCTAssertEqual(s.shown?.question, "Q4")
        XCTAssertNil(s.newerWaiting)
    }

    func testPinningTheNewestHoldsItWhenAnotherArrives() {
        let s = session(2)
        s.togglePin()
        s.cards.append(AnswerCard(time: Date(), question: "Q3"))
        XCTAssertEqual(s.shown?.question, "Q2")
        XCTAssertEqual(s.newerWaiting?.question, "Q3")
        s.togglePin()  // unpin follows the newest again
        XCTAssertEqual(s.shown?.question, "Q3")
    }

    func testStepGoesOlderAndNewerWithoutLeavingTheList() {
        let s = session(3)
        s.step(1); XCTAssertEqual(s.shown?.question, "Q2")
        s.step(1); s.step(1); XCTAssertEqual(s.shown?.question, "Q1")  // stops at the oldest
        s.step(-1); s.step(-1); s.step(-1); XCTAssertEqual(s.shown?.question, "Q3")
        XCTAssertNil(s.viewingID)  // back on the newest, so it follows again
    }

    func testTextSizeStaysInRange() {
        let s = Session()
        s.textScale = 1.0
        for _ in 0..<20 { s.bumpText(0.1) }
        XCTAssertEqual(s.textScale, 1.6, accuracy: 0.001)
        for _ in 0..<20 { s.bumpText(-0.1) }
        XCTAssertEqual(s.textScale, 0.8, accuracy: 0.001)
        s.textScale = 1.0
    }
}
