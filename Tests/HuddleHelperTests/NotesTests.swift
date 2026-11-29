import XCTest
@testable import HuddleHelper

final class NotesTests: XCTestCase {
    // 2026-11-17 10:00:00 UTC = 15:30:00 IST
    private let start = Date(timeIntervalSince1970: 1_794_909_600)

    func testMarkdownLayout() {
        let lines = [Line(start: start, speaker: .them, text: "check the option chain"),
                     Line(start: start.addingTimeInterval(5), speaker: .me, text: "okay")]
        let asked = [Explanation(time: start.addingTimeInterval(60), question: "what?", answer: "It means X")]
        let md = Notes.markdown(start: start, end: start.addingTimeInterval(125), summary: "## What was discussed\nstuff",
                                explanations: asked, lines: lines)
        XCTAssertTrue(md.hasPrefix("# Huddle 2026-11-17 15:30 IST\n\nDuration: 2 min 5 s\n"))
        let order = ["## What was discussed", "## Explanations during the call", "### 15:31:00 - what?",
                     "It means X", "## Transcript", "[15:30:00] Them: check the option chain", "[15:30:05] Me: okay"]
        let positions = order.map { md.range(of: $0)?.lowerBound }
        XCTAssertFalse(positions.contains { $0 == nil }, "missing section in \(md)")
        XCTAssertEqual(positions.compactMap { $0 }, positions.compactMap { $0 }.sorted())
    }

    func testNoExplanations() {
        let md = Notes.markdown(start: start, end: start, summary: "s", explanations: [], lines: [])
        XCTAssertTrue(md.contains("## Explanations during the call\n\nNone."))
    }
}
