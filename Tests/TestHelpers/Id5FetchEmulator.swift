import Foundation

/// Wraps `MockHTTPServer` with stub helpers shaped for the ID5 `/gac/v1` fetch endpoint.
public final class Id5FetchEmulator: @unchecked Sendable {

    public static let path = "/gac/v1"

    public let server: MockHTTPServer

    public init() {
        self.server = MockHTTPServer()
    }

    public func start() throws { try server.start() }
    public func stop() throws { try server.stop() }
    public func reset() { server.reset() }

    public var fetchURL: String { "\(server.baseURL)\(Self.path)" }
    public var requests: [MockHTTPServer.RecordedRequest] { server.requests }

    public func stubSuccess(_ body: FetchResponseBody = FetchResponseBody()) {
        server.enqueue(.init(status: 200, body: body.toJSON()))
    }

    public func stubSuccessSequence(_ first: FetchResponseBody, _ second: FetchResponseBody) {
        stubSuccess(first)
        stubSuccess(second)
    }

    public func stubDelayedSuccess(_ body: FetchResponseBody = FetchResponseBody(), delayMs: Int) {
        server.enqueue(.init(status: 200, body: body.toJSON(), delayMs: delayMs))
    }

    public func stubResponse(status: Int, body: String = "") {
        server.enqueue(.init(
            status: status,
            body: body,
            contentType: body.isEmpty ? "text/plain" : "application/json"
        ))
    }
}
