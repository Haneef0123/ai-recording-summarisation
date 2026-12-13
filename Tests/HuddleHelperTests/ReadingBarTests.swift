import XCTest
@testable import HuddleHelper

@MainActor
final class ReadingBarTests: XCTestCase {
    private func card(_ question: String) -> AnswerCard {
        var card = AnswerCard(time: Date(), question: question)
        card.text = "**Key points**\n- a\n\n**Say it**\nOne. Two. Three."
        return card
    }

    func testCurrentLineStartsAtFirstAndStaysInRange() {
        let session = Session(); session.cards = [card("q")]
        XCTAssertEqual(session.currentLine, 0)
        session.stepLine(1, of: 3); XCTAssertEqual(session.currentLine, 1)
        session.stepLine(5, of: 3); XCTAssertEqual(session.currentLine, 2)
        session.stepLine(-9, of: 3); XCTAssertEqual(session.currentLine, 0)
    }

    func testCurrentLineRestartsForANewAnswer() {
        let session = Session(); session.cards = [card("a")]
        session.stepLine(1, of: 3)
        session.cards.append(card("b"))
        XCTAssertEqual(session.currentLine, 0)
    }

    func testDarkIsTheDefaultAndALaterChoiceIsKept() {
        let name = "hh-look-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("Light", forKey: "look")
        XCTAssertEqual(Session.initialLook(defaults), .dark)  // an earlier choice moves to Dark once
        defaults.set("Light", forKey: "look")
        XCTAssertEqual(Session.initialLook(defaults), .light)  // then your choice stays
    }
}
