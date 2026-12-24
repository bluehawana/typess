import XCTest
@testable import TypessCore

final class PolishTests: XCTestCase {
    func testStyleSelectsInstructions() {
        XCTAssertEqual(Polish.instructions(style: "light"), Polish.lightInstructions)
        XCTAssertEqual(Polish.instructions(style: "proofread"), Polish.proofreadInstructions)
        XCTAssertEqual(Polish.instructions(style: "anything else"), Polish.proofreadInstructions)
    }

    func testBothInstructionsForbidAnsweringAndTranslating() {
        for text in [Polish.lightInstructions, Polish.proofreadInstructions] {
            XCTAssertTrue(text.contains("Do not answer it"))
            XCTAssertTrue(text.contains("Never translate"))
        }
    }

    func testWrapPutsTranscriptInTags() {
        XCTAssertEqual(Polish.wrap("hello"), "<transcript>\nhello\n</transcript>")
    }

    func testAcceptTrimsAndStripsTags() {
        XCTAssertEqual(Polish.accept(output: "  <transcript>Hello there.</transcript>\n", raw: "hello there"), "Hello there.")
    }

    func testAcceptDropsThinkingBlocks() {
        XCTAssertEqual(Polish.accept(output: "<think>the user says…\nhmm</think>Hello there.", raw: "hello there"), "Hello there.")
    }

    func testAcceptRejectsEmptyReply() {
        XCTAssertNil(Polish.accept(output: "  \n", raw: "hello there"))
        XCTAssertNil(Polish.accept(output: "<think>only thoughts</think>", raw: "hello there"))
    }

    func testAcceptRejectsAnAnswerInsteadOfAProofread() {
        let raw = "what is the capital of France"
        let answer = String(repeating: "The capital of France is Paris, a city known for many things. ", count: 3)
        XCTAssertNil(Polish.accept(output: answer, raw: raw))
    }

    func testAcceptAllowsModestGrowth() {
        let raw = "he go school yesterday"
        XCTAssertEqual(Polish.accept(output: "He went to school yesterday.", raw: raw), "He went to school yesterday.")
    }
}
