import XCTest
@testable import HuddleHelper

final class RepoKnowledgeTests: XCTestCase {
    private func notes() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("repo-knowledge-\(UUID().uuidString)")
        let fm = FileManager.default
        for (name, files) in [("beta", ["digest.md": "BETA DIGEST", "glossary.md": "BETA TERMS"]),
                              ("alpha", ["digest.md": "ALPHA DIGEST"]),
                              ("no-digest", ["overview.md": "x"])] {
            try fm.createDirectory(at: dir.appendingPathComponent(name), withIntermediateDirectories: true)
            for (file, text) in files { try text.write(to: dir.appendingPathComponent("\(name)/\(file)"), atomically: true, encoding: .utf8) }
        }
        try "loose".write(to: dir.appendingPathComponent("digest.md"), atomically: true, encoding: .utf8)  // a file, not a repo
        return dir
    }

    func testOnlyFoldersWithADigestCountAndTheyAreSorted() throws {
        XCTAssertEqual(RepoKnowledge.repos(in: try notes()), ["alpha", "beta"])
    }

    func testPromptHasEachDigestAndGlossaryAndTheFolder() throws {
        let dir = try notes()
        let text = try XCTUnwrap(RepoKnowledge.prompt(in: dir))
        for part in ["ALPHA DIGEST", "BETA DIGEST", "BETA TERMS", "# Repo: alpha", dir.path, "Not in repo notes"] {
            XCTAssertTrue(text.contains(part), part)
        }
        XCTAssertFalse(text.contains("loose"))
    }

    func testNoNotesMeansNoPrompt() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString)")
        XCTAssertEqual(RepoKnowledge.repos(in: missing), [])
        XCTAssertNil(RepoKnowledge.prompt(in: missing))
    }

    @MainActor func testToolsAreOnlyOnWithKnowledge() {
        func tools(_ k: String?) -> String? {
            let a = Claude.chatArguments(knowledge: k)
            return a.firstIndex(of: "--tools").map { a[$0 + 1] }
        }
        XCTAssertEqual(tools(nil), "")
        XCTAssertEqual(tools("notes"), "Read,Grep,Glob")
        XCTAssertTrue(Claude.chatArguments(knowledge: "MY NOTES").last?.contains("MY NOTES") == true)
        XCTAssertFalse(Claude.chatArguments(knowledge: nil).last?.contains("Repo:") == true)
    }
}
