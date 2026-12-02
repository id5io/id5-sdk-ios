import Foundation
import NIO
import NIOHTTP1

/// Minimal HTTP/1.1 server backed by SwiftNIO. Cross-platform (macOS + Linux).
///
/// Tests enqueue `StubResponse`s via `enqueue(_:)` (or convenience wrappers); each incoming
/// request consumes the next one. Recorded requests are exposed via `requests`. Designed to
/// be ID5-agnostic — see `Id5FetchEmulator` for the project-specific wrapper.
public final class MockHTTPServer: @unchecked Sendable {

    public struct StubResponse: Sendable {
        public let status: Int
        public let body: String
        public let contentType: String
        public let delayMs: Int

        public init(status: Int, body: String, contentType: String = "application/json", delayMs: Int = 0) {
            self.status = status
            self.body = body
            self.contentType = contentType
            self.delayMs = delayMs
        }
    }

    public struct RecordedRequest: Sendable {
        public let method: String
        public let path: String
        public let headers: [(String, String)]
        public let body: Data

        public var bodyString: String { String(data: body, encoding: .utf8) ?? "" }

        public func bodyJSON() -> [String: Any]? {
            try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        }
    }

    private let group: EventLoopGroup
    private var channel: Channel?
    private let lock = NSLock()
    private var stubs: [StubResponse] = []
    private var recorded: [RecordedRequest] = []

    public init() {
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    }

    deinit {
        try? group.syncShutdownGracefully()
    }

    public var port: Int {
        channel?.localAddress?.port ?? 0
    }

    public var baseURL: String {
        "http://127.0.0.1:\(port)"
    }

    public func start() throws {
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 8)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { [weak self] channel in
                channel.pipeline.configureHTTPServerPipeline(withErrorHandling: true).flatMap {
                    channel.pipeline.addHandler(MockHTTPHandler(server: self))
                }
            }
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
        self.channel = try bootstrap.bind(host: "127.0.0.1", port: 0).wait()
    }

    public func stop() throws {
        try channel?.close().wait()
        channel = nil
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        stubs.removeAll()
        recorded.removeAll()
    }

    public func enqueue(_ stub: StubResponse) {
        lock.lock(); defer { lock.unlock() }
        stubs.append(stub)
    }

    public var requests: [RecordedRequest] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    fileprivate func nextStub() -> StubResponse {
        lock.lock(); defer { lock.unlock() }
        if stubs.isEmpty {
            return StubResponse(status: 404, body: "No stub configured", contentType: "text/plain")
        }
        return stubs.removeFirst()
    }

    fileprivate func record(_ request: RecordedRequest) {
        lock.lock(); defer { lock.unlock() }
        recorded.append(request)
    }
}

private final class MockHTTPHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private weak var server: MockHTTPServer?
    private var head: HTTPRequestHead?
    private var bodyBuffer = ByteBuffer()

    init(server: MockHTTPServer?) {
        self.server = server
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            self.head = head
            self.bodyBuffer.clear()
        case .body(var chunk):
            self.bodyBuffer.writeBuffer(&chunk)
        case .end:
            guard let head = self.head, let server = server else { return }
            let bodyData = Data(self.bodyBuffer.readableBytesView)
            let headerPairs: [(String, String)] = head.headers.map { ($0.name, $0.value) }
            let recorded = MockHTTPServer.RecordedRequest(
                method: head.method.rawValue,
                path: head.uri,
                headers: headerPairs,
                body: bodyData
            )
            server.record(recorded)

            let stub = server.nextStub()
            let respond: () -> Void = { [weak self] in
                guard let self = self else { return }
                self.writeResponse(context: context, stub: stub)
            }
            if stub.delayMs > 0 {
                context.eventLoop.scheduleTask(in: .milliseconds(Int64(stub.delayMs))) {
                    respond()
                }
            } else {
                respond()
            }
            self.head = nil
            self.bodyBuffer.clear()
        }
    }

    private func writeResponse(context: ChannelHandlerContext, stub: MockHTTPServer.StubResponse) {
        var headers = HTTPHeaders()
        headers.add(name: "content-type", value: stub.contentType)
        let bodyBytes = Array(stub.body.utf8)
        headers.add(name: "content-length", value: "\(bodyBytes.count)")
        headers.add(name: "connection", value: "close")
        let head = HTTPResponseHead(
            version: .http1_1,
            status: HTTPResponseStatus(statusCode: stub.status),
            headers: headers
        )
        context.write(self.wrapOutboundOut(.head(head)), promise: nil)
        if !bodyBytes.isEmpty {
            var buffer = context.channel.allocator.buffer(capacity: bodyBytes.count)
            buffer.writeBytes(bodyBytes)
            context.write(self.wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        }
        let promise = context.eventLoop.makePromise(of: Void.self)
        context.writeAndFlush(self.wrapOutboundOut(.end(nil)), promise: promise)
        promise.futureResult.whenComplete { _ in
            context.close(promise: nil)
        }
    }
}
