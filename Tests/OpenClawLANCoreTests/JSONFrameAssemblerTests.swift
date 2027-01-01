import XCTest
@testable import OpenClawLANCore

/// Regression tests for frame reassembly.
///
/// The Gateway's `hello-ok` payload is large enough that some WebSocket
/// implementations deliver it as several text pieces. A client that decodes each
/// piece separately sees broken JSON and never completes the handshake.
final class JSONFrameAssemblerTests: XCTestCase {
    func testSingleCompleteFrameIsReturned() {
        var assembler = JSONFrameAssembler()
        let frames = assembler.append("{\"type\":\"event\",\"event\":\"x\"}")
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0], "{\"type\":\"event\",\"event\":\"x\"}")
    }

    func testFrameSplitAcrossPiecesIsReassembled() {
        var assembler = JSONFrameAssembler()
        // The first piece ends mid-key, the second still lacks the closing braces.
        XCTAssertTrue(assembler.append("{\"type\":\"res\",\"id\":\"req-1\",\"ok\":tr").isEmpty)
        XCTAssertTrue(assembler.append("ue,\"payload\":{\"protocol\":4}").isEmpty)
        let frames = assembler.append("}")
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0], "{\"type\":\"res\",\"id\":\"req-1\",\"ok\":true,\"payload\":{\"protocol\":4}}")
    }

    func testMultipleFramesInOnePieceAreReturnedInOrder() {
        var assembler = JSONFrameAssembler()
        let frames = assembler.append("{\"a\":1}{\"b\":2}{\"c\":3}")
        XCTAssertEqual(frames, ["{\"a\":1}", "{\"b\":2}", "{\"c\":3}"])
    }

    func testBracesInsideStringsDoNotBreakBalancing() {
        var assembler = JSONFrameAssembler()
        let frames = assembler.append("{\"text\":\"a } b { c\",\"n\":1}")
        XCTAssertEqual(frames.count, 1)
        XCTAssertEqual(frames[0], "{\"text\":\"a } b { c\",\"n\":1}")
    }

    func testEscapedQuotesDoNotBreakBalancing() {
        var assembler = JSONFrameAssembler()
        let frames = assembler.append("{\"text\":\"he said \\\"hi\\\" }\"}")
        XCTAssertEqual(frames.count, 1)
    }

    func testNestedObjectsAndArraysBalanceCorrectly() {
        var assembler = JSONFrameAssembler()
        let frames = assembler.append("{\"a\":[{\"b\":[1,2,{\"c\":3}]}],\"d\":{\"e\":{\"f\":1}}}")
        XCTAssertEqual(frames.count, 1)
    }

    func testFrameSplitInsideArrayOfMethods() throws {
        // This is the exact shape that broke the handshake: a long features.methods
        // array split mid-element.
        var assembler = JSONFrameAssembler()
        let head = "{\"type\":\"res\",\"payload\":{\"features\":{\"methods\":[\"alpha\",\"beta"
        let tail = "\",\"gamma\"]}}}"
        XCTAssertTrue(assembler.append(head).isEmpty)
        let frames = assembler.append(tail)
        XCTAssertEqual(frames.count, 1)

        let frame = try JSONDecoder().decode(GatewayFrame.self, from: Data(frames[0].utf8))
        XCTAssertEqual(frame.payload?["features"]?["methods"]?.arrayValue?.count, 3)
    }

    func testGarbageBeforeFrameIsDiscarded() {
        var assembler = JSONFrameAssembler()
        let frames = assembler.append("garbage{\"a\":1}")
        XCTAssertEqual(frames, ["{\"a\":1}"])
    }

    func testPendingReportsUnfinishedContent() {
        var assembler = JSONFrameAssembler()
        assembler.append("{\"a\":1")
        XCTAssertEqual(assembler.pending, "{\"a\":1")
    }
}
