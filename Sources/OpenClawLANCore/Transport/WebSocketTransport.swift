import Foundation

#if canImport(FoundationNetworking)
// On Linux, URLSession and the WebSocket types live in FoundationNetworking.
import FoundationNetworking
#endif

#if canImport(Security)
import Security
#endif

/// A minimal WebSocket client for the Gateway protocol.
///
/// The Gateway speaks WebSocket text frames with JSON payloads. This transport is
/// deliberately small: it does the client handshake, sends text frames, and surfaces
/// text frames plus ping/pong/close events to the caller.
///
/// It is implemented on top of `URLSessionWebSocketTask` so it works on iOS and on
/// Linux (for the test suite) without extra dependencies.
public actor WebSocketTransport {
    public enum TransportEvent: Sendable {
        case text(String)
        case ping
        case pong
        case close(code: UInt16, reason: String)
        case failure(Error)
    }

    private var task: URLSessionWebSocketTask?
    /// Recreated for every connection. `close()` invalidates the session, so a
    /// transport that is reused after a disconnect needs a fresh one.
    private var session: URLSession
    private var continuation: AsyncStream<TransportEvent>.Continuation?
    private var stream: AsyncStream<TransportEvent>
    private var receiveTask: Task<Void, Never>?
    /// The pinned certificate fingerprint, when the Gateway uses a self-signed cert.
    private let pin: TLSPin?
    /// Retained for the lifetime of the transport when the platform supports
    /// certificate pinning through a session delegate.
    private var delegate: AnyObject?

    public init(pin: TLSPin? = nil) {
        self.pin = pin
        var capturedContinuation: AsyncStream<TransportEvent>.Continuation?
        self.stream = AsyncStream { continuation in
            capturedContinuation = continuation
        }
        self.continuation = capturedContinuation

        #if canImport(Security)
        if let pin {
            let delegate = SessionDelegate(pin: pin)
            self.delegate = delegate
            self.session = Self.makeSession(delegate: delegate)
        } else {
            self.session = Self.makeSession()
        }
        #else
        if let pin {
            let delegate = SessionDelegate(pin: pin)
            self.delegate = delegate
            self.session = Self.makeSession(delegate: delegate)
        } else {
            self.session = Self.makeSession()
        }
        #endif
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }

    private static func makeSession(delegate: SessionDelegate) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    /// The stream of transport events. One consumer per transport.
    public var events: AsyncStream<TransportEvent> { stream }

    /// Opens the connection. The caller must have validated the endpoint with `LANPolicy`.
    ///
    /// Calling this after a `close()` starts a fresh session and event stream, so a
    /// single transport can be reused across reconnects.
    public func connect(to url: URL, headers: [String: String] = [:]) async throws {
        // A previous connection may have invalidated the session.
        if task == nil {
            if let delegate = delegate as? SessionDelegate {
                session = Self.makeSession(delegate: delegate)
            } else {
                session = Self.makeSession()
            }
            var capturedContinuation: AsyncStream<TransportEvent>.Continuation?
            stream = AsyncStream { continuation in
                capturedContinuation = continuation
            }
            continuation = capturedContinuation
        }

        var request = URLRequest(url: url)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let task = session.webSocketTask(with: request)
        self.task = task
        task.resume()
        receiveTask = Task { [weak self] in
            await self?.receiveLoop(task)
        }
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    continuation?.yield(.text(text))
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        continuation?.yield(.text(text))
                    }
                @unknown default:
                    break
                }
            } catch is CancellationError {
                return
            } catch {
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                    return
                }
                continuation?.yield(.failure(error))
                return
            }
        }
    }

    /// Sends a text frame.
    public func send(text: String) async throws {
        guard let task else {
            throw TransportError.notConnected
        }
        try await task.send(.string(text))
    }

    /// Sends a binary frame.
    public func send(data: Data) async throws {
        guard let task else {
            throw TransportError.notConnected
        }
        try await task.send(.data(data))
    }

    /// Sends a pong. The Gateway requires a pong within 25 seconds of its ping.
    public func sendPong() async {
        guard let task else { return }
        task.sendPing { _ in }
    }

    /// Closes the connection.
    public func close(code: UInt16 = 1000, reason: String = "") async {
        receiveTask?.cancel()
        receiveTask = nil
        let closeCode = URLSessionWebSocketTask.CloseCode(rawValue: Int(code)) ?? .normalClosure
        task?.cancel(with: closeCode, reason: reason.data(using: .utf8))
        task = nil
        // Invalidate the session so its worker threads do not keep the process alive.
        session.invalidateAndCancel()
        continuation?.finish()
        continuation = nil
    }

    /// Sends a ping and waits for the matching pong.
    public func ping() async throws {
        guard let task else {
            throw TransportError.notConnected
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let box = ResumeOnce(continuation)
            task.sendPing { error in
                box.resume(with: error.map { Result<Void, Error>.failure($0) } ?? .success(()))
            }
        }
    }

    public enum TransportError: Error, Equatable {
        case notConnected
    }
}

/// Resumes a continuation at most once, from any thread.
///
/// `URLSessionWebSocketTask.sendPing` may invoke its completion handler on a
/// background queue, so the guard has to be thread safe.
final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var finished = false

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    func resume(with result: Result<Void, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()

        guard let continuation else { return }
        continuation.resume(with: result)
    }
}

