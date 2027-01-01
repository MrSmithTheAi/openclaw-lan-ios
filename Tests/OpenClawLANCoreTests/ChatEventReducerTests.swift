import XCTest
@testable import OpenClawLANCore

/// Tests for the conversation reducer.
///
/// The reducer holds the protocol decisions about what a `chat` event means. These
/// tests use the exact event shapes the Gateway sends.
final class ChatEventReducerTests: XCTestCase {
    private func delta(_ text: String, replace: Bool = false, runId: String = "run-1") -> JSONValue {
        .object([
            "runId": .string(runId),
            "state": .string("delta"),
            "deltaText": .string(text),
            "replace": .bool(replace),
        ])
    }

    func testDeltasAccumulate() {
        var reducer = ChatEventReducer()
        reducer.apply(delta("Hello"))
        reducer.apply(delta(" world"))
        XCTAssertEqual(reducer.streamingText, "Hello world")
        XCTAssertTrue(reducer.messages.isEmpty, "deltas do not create messages")
    }

    func testReplaceResetsStreamedText() {
        var reducer = ChatEventReducer()
        reducer.apply(delta("stale"))
        reducer.apply(delta("fresh", replace: true))
        XCTAssertEqual(reducer.streamingText, "fresh")
    }

    func testFinalPromotesStreamedTextToAMessage() {
        var reducer = ChatEventReducer()
        reducer.apply(delta("Hello"))
        reducer.apply(delta(" world"))
        reducer.apply(.object([
            "runId": .string("run-1"),
            "state": .string("final"),
        ]))
        XCTAssertEqual(reducer.messages.count, 1)
        XCTAssertEqual(reducer.messages[0].text, "Hello world")
        XCTAssertEqual(reducer.messages[0].role, .assistant)
        XCTAssertTrue(reducer.streamingText.isEmpty)
    }

    func testFinalUsesMessageContentBlocks() {
        var reducer = ChatEventReducer()
        reducer.apply(.object([
            "runId": .string("run-2"),
            "state": .string("final"),
            "message": .object([
                "role": .string("assistant"),
                "content": .array([
                    .object(["type": .string("text"), "text": .string("from blocks")]),
                ]),
            ]),
        ]))
        XCTAssertEqual(reducer.messages.count, 1)
        XCTAssertEqual(reducer.messages[0].text, "from blocks")
    }

    func testErrorBecomesASystemMessage() {
        var reducer = ChatEventReducer()
        reducer.apply(.object([
            "runId": .string("run-3"),
            "state": .string("error"),
            "errorMessage": .string("rate limited"),
        ]))
        XCTAssertEqual(reducer.messages.count, 1)
        XCTAssertEqual(reducer.messages[0].role, .system)
        XCTAssertEqual(reducer.messages[0].text, "rate limited")
    }

    func testAbortedBecomesASystemMessage() {
        var reducer = ChatEventReducer()
        reducer.apply(.object([
            "runId": .string("run-4"),
            "state": .string("aborted"),
        ]))
        XCTAssertEqual(reducer.messages[0].role, .system)
        XCTAssertEqual(reducer.messages[0].text, "The run was interrupted.")
    }

    func testStatusEventsAreIgnored() {
        var reducer = ChatEventReducer()
        reducer.apply(.object([
            "runId": .string("run-5"),
            "state": .string("status"),
            "phase": .string("starting_model"),
        ]))
        XCTAssertTrue(reducer.messages.isEmpty)
        XCTAssertTrue(reducer.streamingText.isEmpty)
    }

    func testUserMessagesAreAppended() {
        var reducer = ChatEventReducer()
        reducer.appendUserMessage(id: "msg-1", text: "hi")
        XCTAssertEqual(reducer.messages.count, 1)
        XCTAssertEqual(reducer.messages[0].role, .user)
        XCTAssertEqual(reducer.messages[0].text, "hi")
    }

    func testHistoryReplacesTheConversation() {
        var reducer = ChatEventReducer()
        reducer.appendUserMessage(id: "msg-1", text: "old")
        reducer.applyHistory(rows: [
            .object(["id": .string("a"), "role": .string("user"), "text": .string("one")]),
            .object(["id": .string("b"), "role": .string("assistant"), "text": .string("two")]),
        ])
        XCTAssertEqual(reducer.messages.count, 2)
        XCTAssertEqual(reducer.messages[0].text, "one")
        XCTAssertEqual(reducer.messages[1].role, .assistant)
    }

    func testHistorySkipsRowsWithNoText() {
        var reducer = ChatEventReducer()
        reducer.applyHistory(rows: [
            .object(["id": .string("a"), "role": .string("user")]),
            .object(["id": .string("b"), "role": .string("assistant"), "text": .string("keep")]),
        ])
        XCTAssertEqual(reducer.messages.count, 1)
        XCTAssertEqual(reducer.messages[0].text, "keep")
    }

    func testHistoryReadsMessageObjects() {
        var reducer = ChatEventReducer()
        reducer.applyHistory(rows: [
            .object([
                "id": .string("a"),
                "role": .string("assistant"),
                "message": .object([
                    "content": .array([
                        .object(["type": .string("text"), "text": .string("nested")]),
                    ]),
                ]),
            ]),
        ])
        XCTAssertEqual(reducer.messages.first?.text, "nested")
    }

    func testResetClearsEverything() {
        var reducer = ChatEventReducer()
        reducer.appendUserMessage(id: "m", text: "x")
        reducer.apply(delta("partial"))
        reducer.reset()
        XCTAssertTrue(reducer.messages.isEmpty)
        XCTAssertTrue(reducer.streamingText.isEmpty)
    }
}

/// Tests for parsing the session list.
final class SessionSummaryTests: XCTestCase {
    func testParsesRowsWithKeyAndTitle() {
        let result: JSONValue = .object([
            "sessions": .array([
                .object([
                    "id": .string("s1"),
                    "key": .string("agent:main:peer"),
                    "title": .string("Peer chat"),
                    "agentId": .string("main"),
                ]),
            ]),
        ])
        let sessions = SessionSummary.parse(result)
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].key, "agent:main:peer")
        XCTAssertEqual(sessions[0].title, "Peer chat")
        XCTAssertEqual(sessions[0].agentId, "main")
    }

    func testTitleFallsBackToKey() {
        let result: JSONValue = .object([
            "sessions": .array([
                .object(["key": .string("agent:main:peer")]),
            ]),
        ])
        let sessions = SessionSummary.parse(result)
        XCTAssertEqual(sessions[0].title, "agent:main:peer")
        XCTAssertEqual(sessions[0].id, "agent:main:peer")
    }

    func testRowsWithoutAKeyAreSkipped() {
        let result: JSONValue = .object([
            "sessions": .array([
                .object(["id": .string("no-key")]),
                .object(["key": .string("good")]),
            ]),
        ])
        let sessions = SessionSummary.parse(result)
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].key, "good")
    }

    func testEmptyResultIsEmpty() {
        XCTAssertTrue(SessionSummary.parse(.object([:])).isEmpty)
    }
}
