import XCTest
@testable import HuddleHelper

final class MyStoriesTests: XCTestCase {
    private func file(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stories-\(UUID().uuidString).md")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private let sample = """
        # My stories (DRAFT)
        notes at the top

        ## Story: Confirmed one
        Status: confirmed
        Fits questions about: a bug
        I fixed the loop.
        TO CONFIRM: who reviewed it
        Check before saying
        - Do not say it was production

        ## Story: Still a draft
        Status: draft
        SECRET DRAFT FACT

        ## Reference: Also confirmed
        status: Confirmed
        Pages got faster.
        """

    func testOnlyConfirmedSectionsLoadAndUnconfirmedLinesAreDropped() throws {
        let stories = MyStories.confirmed(in: try file(sample))
        XCTAssertEqual(stories.count, 2)
        XCTAssertTrue(stories[0].hasPrefix("## Story: Confirmed one"))
        XCTAssertTrue(stories[0].contains("I fixed the loop."))
        XCTAssertTrue(stories[0].contains("Do not say it was production"), "the check-before-saying lines stay")
        XCTAssertFalse(stories.joined().contains("TO CONFIRM"))
        XCTAssertFalse(stories.joined().contains("SECRET DRAFT FACT"))
        XCTAssertFalse(stories.joined().contains("notes at the top"))
    }

    func testNoFileOrNoConfirmedStoryMeansNothingIsSent() throws {
        XCTAssertNil(MyStories.prompt(in: try file("## Story: x\nStatus: draft\nfact")))
        XCTAssertNil(MyStories.prompt(in: FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).md")))
    }

    func testThePromptHasTheRulesAndTheStoriesAndGoesIntoTheInstructions() throws {
        let text = try XCTUnwrap(MyStories.prompt(in: try file(sample)))
        for part in ["Story: Confirmed one", "never add a fact", "No matching story", "Closest: "] { XCTAssertTrue(text.contains(part), part) }
        XCTAssertTrue(try XCTUnwrap(Claude.chatArguments(knowledge: nil, stories: text).last).contains("I fixed the loop."))
        XCTAssertFalse(try XCTUnwrap(Claude.chatArguments(knowledge: nil).last).contains("I fixed the loop."))
    }
}
