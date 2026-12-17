import XCTest
@testable import HuddleHelper

@MainActor
final class TaskTagTests: XCTestCase {
    private func card(_ text: String, loading: Bool = false) -> AnswerCard {
        var c = AnswerCard(time: Date(), question: "q"); c.text = text; c.loading = loading; return c
    }
    private let build = "kind: build; size: large; confidence: high\n**Key points**\n- Debounce\n**Say it**\nI would build a controlled input."

    func testTheTagLineComesOffTheAnswerAndIsRead() {
        let parts = AnswerParts.parse(build)
        XCTAssertEqual(parts.kind, .build)
        XCTAssertEqual(parts.size, .large)
        XCTAssertEqual(parts.keyPoints, ["Debounce"])  // the tag is not shown as a point
        XCTAssertFalse(AnswerParts.split(build).body.contains("kind:"))
    }

    func testTheTagIsReadInBackticksBracketsAndAnyCase() {
        for line in ["`kind: explain; size: small; confidence: high`", "[Kind: Explain; Size: Small; Confidence: Low]", "**kind: explain; size: small**"] {
            let r = AnswerParts.split(line + "\n**Key points**\n- a")
            XCTAssertEqual(r.kind, .explain, line)
            XCTAssertEqual(r.size, .small, line)
            XCTAssertFalse(r.body.contains("kind"), line)
        }
    }

    func testAnswersWithoutATagAreLeftAlone() {
        let text = "**Key points**\n- kind of slow\n**Say it**\nSize matters."
        let r = AnswerParts.split(text)
        XCTAssertEqual(r.body, text)
        XCTAssertNil(r.kind)
        XCTAssertNil(r.size)
    }

    func testAnUnknownKindIsStrippedButNotUsed() {
        let r = AnswerParts.split("kind: magic; size: huge; confidence: high\n**Key points**\n- a")
        XCTAssertNil(r.kind)
        XCTAssertNil(r.size)
        XCTAssertFalse(r.body.contains("magic"))
    }

    func testOnlyMediumAndLargeBuildsSuggestAPlan() {
        func suggests(_ kind: String, _ size: String) -> Bool { AnswerParts.parse("kind: \(kind); size: \(size); confidence: high\n**Key points**\n- a").suggestsPlan }
        XCTAssertTrue(suggests("build", "large"))
        XCTAssertTrue(suggests("build", "medium"))
        XCTAssertFalse(suggests("build", "small"))
        XCTAssertFalse(suggests("explain", "large"))
        XCTAssertFalse(suggests("algo", "medium"))
        XCTAssertFalse(AnswerParts.parse("**Key points**\n- a").suggestsPlan)
    }

    func testThePlanIsOfferedOnlyWhileItCanBeUsed() {
        let session = Session()
        let c = card(build)
        session.cards = [c]
        XCTAssertFalse(session.offersPlan(c))  // nothing kept for it yet
        session.retain(c.id, question: "Build a search box", images: [])
        XCTAssertTrue(session.offersPlan(c))
        XCTAssertFalse(session.offersPlan(c, now: Date().addingTimeInterval(Session.retainFor + 1)))  // kept for 10 minutes
        XCTAssertFalse(session.offersPlan(card(build, loading: true)))
        session.dismissPlan(c.id)
        XCTAssertFalse(session.offersPlan(session.cards[0]))  // "Not now" is remembered
    }

    func testAPlanCardNeverOffersAnotherPlan() {
        let session = Session()
        var plan = card(build); plan.isPlan = true
        session.cards = [plan]
        session.retain(plan.id, question: "x", images: [])
        XCTAssertFalse(session.offersPlan(plan))
    }

    func testOnlyTheThreeNewestAreKept() async {
        let session = Session()
        let now = Date()
        let ids = (0..<5).map { _ in UUID() }
        for (i, id) in ids.enumerated() { session.retain(id, question: "q\(i)", images: [Data([1])], at: now.addingTimeInterval(Double(i))) }
        XCTAssertEqual(Set(session.retained.keys), Set(ids.suffix(3)))
    }

    func testPlanningWithNothingToPlanSaysSo() async {
        let session = Session()
        await session.startLiveCoding()
        XCTAssertNotNil(session.notice)
        XCTAssertTrue(session.cards.isEmpty)
    }
}
