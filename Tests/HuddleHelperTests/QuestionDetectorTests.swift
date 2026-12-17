import XCTest
@testable import HuddleHelper

final class QuestionDetectorTests: XCTestCase {
    func testRealQuestions() {
        for q in ["Which file handles the replay start time?",
                  "What did you find out about the crash?",
                  "Can you check the websocket reconnect logic",  // whisper dropped the "?"
                  "Did you push that change yesterday",
                  // the real 2026-12-13 line: cut mid-sentence, so no "?", and the question is the 2nd sentence
                  "Great to meet you. How would you architect a system using Python to handle real-time streaming data and ensure",
                  "Tell me about your experience with React",
                  "Explain event delegation"] {
            XCTAssertTrue(QuestionDetector.isQuestion(q), q)
        }
    }

    func testNotQuestions() {
        for q in ["Does that make sense?", "Right?", "Okay, right?", "Yeah, makes sense?", "Why?",
                  "So I changed the reducer.", "What I did was refactor the store.",
                  "Okay.", "How I handled it was simple.", "scalability and fault tolerance."] {
            XCTAssertFalse(QuestionDetector.isQuestion(q), q)
        }
    }

    // made-up sentences that copy the shapes of a real interview that went wrong
    func testQuestionsThatStartWithFillerWords() {
        for q in ["So, what is your design for caching at your level to",
                  "okay so so you do you work with anything with kafka",
                  "And then how would you handle the retries",
                  "How fast does your logic pick up that feed",
                  "I want you to talk me through the approach",
                  "Write a function that flattens a nested array",
                  "Okay, implement a debounce with a cancel method"] {
            XCTAssertTrue(QuestionDetector.isQuestion(q), q)
        }
    }

    func testLongCheckInsAndLogisticsAreNotQuestions() {
        for q in ["That is a fair point you are making about the cache, right?",
                  "So right now you have a constant with three items, right?",
                  "Are you able to see my screen?",
                  "Can you refresh the page?",
                  "Are you signed into the sandbox?"] {
            XCTAssertFalse(QuestionDetector.isQuestion(q), q)
        }
        XCTAssertTrue(QuestionDetector.isQuestion("Can you explain how that works, right?"), "a real opener still counts")
    }

    @MainActor
    func testWaitsForTheRestOfAQuestionButNotForever() {
        XCTAssertTrue(Session.shouldWaitForRest(speaking: true, transcribing: 0, waited: 0))
        XCTAssertTrue(Session.shouldWaitForRest(speaking: false, transcribing: 1, waited: 3))
        XCTAssertFalse(Session.shouldWaitForRest(speaking: false, transcribing: 0, waited: 0))
        XCTAssertFalse(Session.shouldWaitForRest(speaking: true, transcribing: 2, waited: 6))
    }
}
