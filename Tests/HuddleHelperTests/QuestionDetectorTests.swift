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
}
