import XCTest
@testable import OpenClawLANCore

/// Tests for reading text out of the Gateway's message shapes.
///
/// A message may carry the text as a plain string, as `openclawDisplayContent`, or
/// inside a `content` array of typed blocks.
final class MessageTextTests: XCTestCase {
    func testPlainTextField() {
        let message: JSONValue = .object(["text": .string("hello")])
        XCTAssertEqual(ChatAPI.displayText(from: message), "hello")
    }

    func testDisplayContentWins() {
        let message: JSONValue = .object([
            "text": .string("raw"),
            "openclawDisplayContent": .string("displayed"),
        ])
        XCTAssertEqual(ChatAPI.displayText(from: message), "displayed")
    }

    func testContentBlockArray() {
        let message: JSONValue = .object([
            "content": .array([
                .object(["type": .string("text"), "text": .string("part one ")]),
                .object(["type": .string("text"), "text": .string("part two")]),
            ])
        ])
        XCTAssertEqual(ChatAPI.displayText(from: message), "part one part two")
    }

    func testNonTextBlocksAreIgnored() {
        let message: JSONValue = .object([
            "content": .array([
                .object(["type": .string("image"), "artifactId": .string("abc")]),
                .object(["type": .string("text"), "text": .string("only text")]),
            ])
        ])
        XCTAssertEqual(ChatAPI.displayText(from: message), "only text")
    }

    func testEmptyMessageReturnsNil() {
        XCTAssertNil(ChatAPI.displayText(from: .object([:])))
        XCTAssertNil(ChatAPI.displayText(from: nil))
        XCTAssertNil(ChatAPI.displayText(from: .object(["text": .string("")])))
    }

    func testContentArrayWithNoTextReturnsNil() {
        let message: JSONValue = .object([
            "content": .array([.object(["type": .string("image")])])
        ])
        XCTAssertNil(ChatAPI.displayText(from: message))
    }
}
