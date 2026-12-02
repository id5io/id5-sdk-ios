import Foundation

/// Source of the User-Agent string sent in the fetch payload.
///
/// `DefaultUAProvider` picks the right strategy at compile time based on what frameworks
/// are available:
/// - **Apple platforms** (`canImport(WebKit) && canImport(UIKit)`): instantiates a
///   `WKWebView` on the main thread at SDK init and runs
///   `evaluateJavaScript("navigator.userAgent")`, caching the result for the SDK lifetime.
///   `resolve(timeoutMs:)` waits (polling) up to the given timeout for that value, then
///   delivers it or the fallback.
/// - **Non-Apple platforms** (Linux CI): `WKWebView` is unavailable; `resolve` delivers the
///   fallback immediately so payload shape stays consistent across platforms.
internal protocol UAProvider: Sendable {
    /// Resolves the device User-Agent, waiting up to `timeoutMs` for the asynchronous
    /// WKWebView resolution and delivering the resolved value, or the fallback on timeout.
    /// Never blocks the caller.
    func resolve(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void)
}

/// Conservative iPhone Safari approximation carrying an `ID5iOSFallback/<version>` product
/// token, so the backend can recognise it as an SDK fallback UA rather than a genuine
/// device. Sent when the WKWebView UA has not resolved in time (Apple) and as the permanent
/// value on non-Apple platforms (Linux CI).
private let sdkFallbackUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
    + "AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 "
    + "ID5iOSFallback/\(ID5SDK.version)"

#if canImport(WebKit) && canImport(UIKit)
import WebKit

internal final class DefaultUAProvider: UAProvider, @unchecked Sendable {

    private static let logger = LoggerFactory.getLogger(category: "DefaultUAProvider")
    private static let pollIntervalMs = 20

    private let lock = NSLock()
    private let pollQueue = DispatchQueue(label: "io.id5.sdk.ua.resolve")
    private var cachedUA: String?
    /// Strong reference held only while the JS evaluation is in flight. Released in the
    /// completion handler so the `WKWebView` (and its associated WebKit process) can be
    /// torn down. Accessed only on the main thread.
    private var webView: WKWebView?

    init() {
        DispatchQueue.main.async { [weak self] in
            self?.fetchUA()
        }
    }

    private func fetchUA() {
        dispatchPrecondition(condition: .onQueue(.main))
        let wv = WKWebView(frame: .zero)
        self.webView = wv
        wv.evaluateJavaScript("navigator.userAgent") { [weak self] value, error in
            // WKWebView delivers JS completion on the main thread per Apple docs.
            guard let self else { return }
            if let error = error {
                Self.logger.warn("UA fetch failed: \(error)")
            }
            self.lock.lock()
            self.cachedUA = value as? String
            self.lock.unlock()
            self.webView = nil
        }
    }

    func resolve(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void) {
        poll(elapsed: 0, timeoutMs: timeoutMs, completion: completion)
    }

    private func poll(elapsed: Int, timeoutMs: Int, completion: @escaping @Sendable (String) -> Void) {
        if let ua = cachedUAValue() {
            completion(ua)
            return
        }
        if elapsed >= timeoutMs {
            completion(sdkFallbackUA)
            return
        }
        pollQueue.asyncAfter(deadline: .now() + .milliseconds(Self.pollIntervalMs)) { [weak self] in
            guard let self else {
                completion(sdkFallbackUA)
                return
            }
            self.poll(elapsed: elapsed + Self.pollIntervalMs, timeoutMs: timeoutMs, completion: completion)
        }
    }

    private func cachedUAValue() -> String? {
        lock.lock(); defer { lock.unlock() }
        return cachedUA
    }
}
#else
internal struct DefaultUAProvider: UAProvider {
    func resolve(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void) {
        completion(sdkFallbackUA)
    }
}
#endif
