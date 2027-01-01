import Foundation

/// Reassembles complete JSON frames from a stream of text fragments.
///
/// Some WebSocket implementations deliver a large text message in several pieces
/// rather than one complete frame. The OpenClaw `hello-ok` payload is large enough
/// to trigger this, so the client assembles frames before decoding them.
///
/// The assembler scans for balanced top-level JSON objects. It tracks string state
/// and escapes, so braces inside strings do not confuse it.
public struct JSONFrameAssembler {
    private var buffer = ""

    public init() {}

    /// Appends a fragment and returns every complete JSON value it now contains.
    public mutating func append(_ fragment: String) -> [String] {
        buffer.append(fragment)

        var frames: [String] = []
        while let frame = extractNext() {
            frames.append(frame)
        }
        return frames
    }

    /// The bytes still waiting for a complete frame.
    public var pending: String { buffer }

    /// Extracts the next complete top-level JSON object, if the buffer holds one.
    private mutating func extractNext() -> String? {
        var index = buffer.startIndex

        // Skip leading whitespace.
        while index < buffer.endIndex, buffer[index].isWhitespace {
            index = buffer.index(after: index)
        }
        guard index < buffer.endIndex else {
            buffer = ""
            return nil
        }
        guard buffer[index] == "{" else {
            // Not a frame start. Drop everything up to the next brace.
            if let next = buffer[index...].firstIndex(of: "{") {
                buffer = String(buffer[next...])
                return extractNext()
            }
            buffer = ""
            return nil
        }

        var depth = 0
        var inString = false
        var isEscaped = false
        var cursor = index

        while cursor < buffer.endIndex {
            let character = buffer[cursor]

            if inString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                switch character {
                case "\"":
                    inString = true
                case "{", "[":
                    depth += 1
                case "}", "]":
                    depth -= 1
                    if depth == 0 {
                        let frame = String(buffer[index...cursor])
                        buffer = String(buffer[buffer.index(after: cursor)...])
                        return frame
                    }
                default:
                    break
                }
            }
            cursor = buffer.index(after: cursor)
        }

        // The frame is incomplete; keep the fragment for the next append.
        buffer = String(buffer[index...])
        return nil
    }
}
