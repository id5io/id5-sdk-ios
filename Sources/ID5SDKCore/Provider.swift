import Foundation

internal enum DeliveredState {
    case id(ID5Id, Consent)
    case noId(NoIdReason)
    case error(Error)
}

// swiftlint:disable:next type_body_length
internal final class DefaultID5IdProvider: ID5IdProvider, @unchecked Sendable {

    private static let consentPollIntervalMs: Int = 20
    private static let attPollIntervalMs: Int = 20
    private static let onIdAccessMinIntervalMs: Int = 30_000

    private final class ListenerEntry {
        weak var listener: (any ID5IdListener)?
        let callbackQueue: DispatchQueue
        init(listener: (any ID5IdListener), callbackQueue: DispatchQueue) {
            self.listener = listener
            self.callbackQueue = callbackQueue
        }

        func dispatch(_ state: DeliveredState) {
            guard let listener = self.listener else { return }
            self.callbackQueue.async {
                switch state {
                case .id(let id, _):
                    listener.onId5IdReady(id)
                case .noId(let reason):
                    listener.onNoId(reason)
                case .error(let error):
                    listener.onError(error)
                }
            }
        }
    }

    private static let logger = LoggerFactory.getLogger(category: "DefaultID5IdProvider")

    private let workQueue: DispatchQueue
    private let defaultCallbackQueue: DispatchQueue
    private let fetcher: any ID5IdFetcher
    private let cache: any ID5IdCache
    private let attStatusProvider: any ATTStatusProvider
    private let config: ProviderConfig
    private var listeners: [ListenerEntry] = []
    private var lastDeliveredState: DeliveredState?
    private let lastProvisioned = ProvisionedIdHolder()
    private var pendingRefresh: DispatchWorkItem?
    private var pendingExpiresAt: Date?
    private var gateAllowed: Bool = false
    private var refreshInFlight: Bool = false
    private var stopped: Bool = false
    private var lastOnIdAccessKickAt: Date?
    private var provisioningWatchdog: DispatchWorkItem?

    init(
        config: ProviderConfig,
        fetcher: any ID5IdFetcher,
        cache: any ID5IdCache,
        attStatusProvider: any ATTStatusProvider,
        workQueue: DispatchQueue = DispatchQueue(label: "io.id5.sdk.provider.work"),
        defaultCallbackQueue: DispatchQueue = DispatchQueue(label: "io.id5.sdk.provider.callback")
    ) {
        self.fetcher = fetcher
        self.cache = cache
        self.attStatusProvider = attStatusProvider
        self.config = config
        self.workQueue = workQueue
        self.defaultCallbackQueue = defaultCallbackQueue
        Self.logger.debug(
            "provider created partnerId=\(config.partner.partnerId) refreshStrategy=\(config.refreshStrategy)"
        )
    }

    var recentId5Id: ID5Id? {
        // Must not wait for workQueue: hosts read this on the main thread and in bid requests.
        guard let provisioned = lastProvisioned.current else { return nil }
        // Each read of a provisioned id counts as a use (nb), against the consent it was
        // delivered under. Enqueued before the refresh below, so that fetch reports this read.
        enqueue { $0.cache.markIdProvisioned(consent: provisioned.consent) }
        if case .onIdAccess = config.refreshStrategy, provisioned.id.expiresAt < Date() {
            kickOnIdAccessRefreshIfNotInFlight()
        }
        return provisioned.id
    }

    func addListener(_ listener: ID5IdListener) {
        addListener(listener, executeOn: defaultCallbackQueue)
    }

    func addListener(_ listener: ID5IdListener, executeOn queue: DispatchQueue) {
        enqueue { provider in
            Self.logger.debug("addListener \(String(describing: type(of: listener)))")
            let entry = ListenerEntry(listener: listener, callbackQueue: queue)
            provider.listeners.append(entry)
            if let lastState = provider.lastDeliveredState {
                entry.dispatch(lastState) // replay last state to the newcomer
            }
        }
    }

    func removeListener(_ listener: ID5IdListener) {
        enqueue { provider in
            Self.logger.debug("removeListener \(String(describing: type(of: listener)))")
            provider.listeners.removeAll { $0.listener == nil || $0.listener === listener }
        }
    }

    func refreshNow() {
        enqueue { provider in
            // A fetch is already running; drop this refresh. The in-flight fetch reads
            // consent/signals fresh, so a second concurrent fetch would carry the same data
            // and only double-count nb and deliver twice. Repeated calls collapse to a no-op.
            if provider.refreshInFlight {
                Self.logger.debug("refreshNow skipped — a fetch is already in flight")
                return
            }
            // A manual refresh supersedes any pending scheduledAuto fire — that
            // one will be re-scheduled on the new response's expiresAt.
            provider.pendingRefresh?.cancel()
            provider.pendingRefresh = nil
            provider.waitForConsent { result in
                switch result {
                case .success(let consent):
                    provider.fetchAndDeliver(consent: consent)
                case .failure(let error):
                    Self.logger.info("Consent wait error \(String(describing: error))")
                    provider.deliver(.error(error))
                }
            }
        }
    }

    /// Full shutdown: drops listeners, clears delivered state and the cached id, so a
    /// subsequent `recentId5Id` read returns nil and a late `addListener` does not replay
    /// a stale value. Subsequent calls are no-ops. The static singleton in `ID5SDK` is
    /// not cleared by `stop()` itself — call `ID5SDK.reset()` to re-initialize with a
    /// different `ProviderConfig`.
    func stop() {
        // Synchronously, so that a read right after stop() already returns nil.
        lastProvisioned.close()
        // Raw workQueue.async — must bypass the `stopped` gate to set the flag.
        // Idempotent: re-entry after stop is a no-op.
        workQueue.async {
            guard !self.stopped else { return }
            Self.logger.info("stop, dropping \(self.listeners.count) listener(s)")
            self.stopped = true
            self.listeners.removeAll()
            self.lastDeliveredState = nil
            self.pendingRefresh?.cancel()
            self.pendingRefresh = nil
            self.pendingExpiresAt = nil
            self.provisioningWatchdog?.cancel()
            self.provisioningWatchdog = nil
            if case .scheduledAuto(let gate) = self.config.refreshStrategy {
                gate.release()
            }
        }
    }

    /// Starts the init flow: serve cached entry if available, then refresh in background
    /// if requiresRefresh. Called by `ID5SDK.initialize` after construction; tests opt in.
    internal func start() {
        enqueue { provider in
            provider.startProvisioningWatchdog()
            provider.observeRefreshGateIfNeeded()
            provider.waitForConsent { result in
                switch result {
                case .success(let consent):
                    let entry = provider.serveFromCacheIfAvailable(consent: consent)
                    if entry.requiresRefresh(consent: consent) {
                        provider.fetchAndDeliver(consent: consent)
                    }
                case .failure(let error):
                    Self.logger.info("Consent wait error \(String(describing: error))")
                    provider.deliver(.error(error))
                }
            }
        }
    }

    internal func deliver(_ state: DeliveredState) {
        enqueue { provider in
            provider.provisioningWatchdog?.cancel()
            provider.provisioningWatchdog = nil
            provider.lastDeliveredState = state
            switch state {
            case .id(let id, let consent):
                Self.logger.info(
                    "deliver id userId=\(id.userId) cached=\(id.isFromCache) n=\(provider.listeners.count)"
                )
                // Keep the id together with the consent it was provisioned under, so reads of
                // `recentId5Id` can keep counting provisions (nb) against it.
                provider.lastProvisioned.set((id: id, consent: consent))
            case .noId(let reason):
                Self.logger.info("deliver noId reason=\(reason.rawValue) n=\(provider.listeners.count)")
                // noId is a revoke — the previously-provisioned id is no longer valid
                provider.lastProvisioned.set(nil)
            case .error(let error):
                Self.logger.error("deliver error \(String(describing: error)) n=\(provider.listeners.count)")
                // errors are transient; keep the last good id
            }
            for entry in provider.listeners {
                entry.dispatch(state)
            }
            provider.listeners.removeAll { $0.listener == nil }
        }
    }

    /// Arms a one-shot timer that delivers `ProvisioningTimeoutError` if the initial
    /// provisioning flow does not reach `deliver(...)` within `provisioningTimeoutMs`.
    /// Cancelled by the first `deliver(...)` of any kind and by `stop()`. Disabled when
    /// `provisioningTimeoutMs == 0`.
    private func startProvisioningWatchdog() {
        let timeout = config.provisioningTimeoutMs
        guard timeout > 0 else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Already running on workQueue (asyncAfter). Re-check stopped flag.
            guard !self.stopped else { return }
            guard self.provisioningWatchdog != nil else { return }
            self.provisioningWatchdog = nil
            Self.logger.error("Provisioning timeout after \(timeout)ms")
            self.deliver(.error(ProvisioningTimeoutError(timeoutMs: timeout)))
        }
        provisioningWatchdog = item
        workQueue.asyncAfter(deadline: .now() + .milliseconds(timeout), execute: item)
    }

    private func observeRefreshGateIfNeeded() {
        guard case .scheduledAuto(let gate) = config.refreshStrategy else { return }
        gate.register(self)
    }

    private func waitForConsent(
        elapsed: Int = 0,
        then: @escaping (Result<Consent, ConsentTimeoutError>) -> Void
    ) {
        if let consent = self.config.consentProvider.getConsent() {
            then(.success(consent))
            return
        }
        let timeout = config.consentTimeoutMs
        if timeout > 0 && elapsed >= timeout {
            then(.failure(ConsentTimeoutError(timeoutMs: timeout)))
            return
        }
        enqueueAfter(delayMs: Self.consentPollIntervalMs) { provider in
            provider.waitForConsent(elapsed: elapsed + Self.consentPollIntervalMs, then: then)
        }
    }

    private func serveFromCacheIfAvailable(consent: Consent) -> CacheEntry {
        let entry = self.cache.getEntry(consent: consent)
        guard entry.isDeliverable(consent: consent) else {
            return entry
        }
        switch entry {
        case .empty:
            break // unreachable: .empty is never deliverable
        case .withId(let id, _, _, _):
            self.deliverId(id, consent: consent)
        case .withoutId(let reason, _, _):
            self.deliver(.noId(reason))
        }
        return entry
    }

    private func fetchAndDeliver(consent: Consent) {
        // Caller is responsible for invoking this from inside an `enqueue` block
        // (or another already-gated workQueue context). The fetcher completion
        // bounces back through `enqueue` so the gate applies again on return.
        self.refreshInFlight = true
        self.waitForATT { attStatus in
            Self.logger.info("fetch att=\(attStatus)")
            self.fetcher.fetch(
                consent: consent,
                cachedId: self.cachedIdFromStorage(consent: consent),
                nb: self.cache.getProvisionedCount(consent: consent)
            ) { [weak self] result in
                self?.enqueue { provider in
                    switch result {
                    case .success(let response):
                        provider.cache.saveId(consent: consent, response: response)
                        provider.deliverId(ID5Id(from: response, isFromCache: false), consent: consent)
                        provider.scheduleAutoRefreshIfNeeded(expiresAt: response.expiresAt)
                    case .failure(let error as NoIdError):
                        provider.cache.saveNoId(consent: consent, reason: error.asReason)
                        provider.deliver(.noId(error.asReason))
                    case .failure(let error):
                        provider.deliver(.error(error))
                    }
                    provider.refreshInFlight = false
                }
            }
        }
    }

    private func scheduleAutoRefreshIfNeeded(expiresAt: Date) {
        guard case .scheduledAuto = config.refreshStrategy else { return }
        pendingExpiresAt = expiresAt
        if gateAllowed {
            scheduleRefreshAt(expiresAt)
        } else {
            Self.logger.debug("scheduledAuto refresh deferred — gate blocked")
        }
    }

    private func scheduleRefreshAt(_ expiresAt: Date) {
        pendingRefresh?.cancel()
        let item = makeCancellableWorkItem { provider in
            // We are the pending item — the field's "future" invariant ends here.
            provider.pendingRefresh = nil
            Self.logger.debug("scheduledAuto refresh firing")
            provider.refreshNow()
        }
        pendingRefresh = item
        let delay = max(0, expiresAt.timeIntervalSinceNow)
        Self.logger.debug("scheduledAuto refresh in \(delay)s")
        workQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    fileprivate func handleRefreshAllowed() {
        gateAllowed = true
        Self.logger.debug("refresh gate allowed")
        guard let expiresAt = pendingExpiresAt else { return }
        if expiresAt.timeIntervalSinceNow <= 0 {
            Self.logger.debug("gate allowed past expiresAt — firing refreshNow")
            refreshNow()
        } else {
            scheduleRefreshAt(expiresAt)
        }
    }

    fileprivate func handleRefreshBlocked() {
        gateAllowed = false
        Self.logger.debug("refresh gate blocked")
        pendingRefresh?.cancel()
        pendingRefresh = nil
    }

    private func kickOnIdAccessRefreshIfNotInFlight() {
        enqueue { provider in
            if provider.refreshInFlight {
                Self.logger.debug("onIdAccess refresh skipped — already in flight")
                return
            }
            // Rate-limit: a sequence of stale reads after a failed fetch (which leaves
            // lastProvisioned untouched) would otherwise trigger a refresh per read.
            let now = Date()
            if let last = provider.lastOnIdAccessKickAt,
               now.timeIntervalSince(last) * 1000 < Double(Self.onIdAccessMinIntervalMs) {
                Self.logger.debug("onIdAccess refresh skipped — within rate-limit window")
                return
            }
            provider.lastOnIdAccessKickAt = now
            Self.logger.debug("onIdAccess refresh triggered by recentId5Id read")
            provider.waitForConsent { result in
                switch result {
                case .success(let consent):
                    provider.fetchAndDeliver(consent: consent)
                case .failure(let error):
                    Self.logger.info("Consent wait error \(String(describing: error))")
                    provider.deliver(.error(error))
                }
            }
        }
    }

    private func waitForATT(
        elapsed: Int = 0,
        then: @escaping (ATTStatus) -> Void
    ) {
        let status = self.attStatusProvider.currentStatus()
        if status.isFinal {
            then(status)
            return
        }
        let timeout = config.attTimeoutMs
        if timeout > 0 && elapsed >= timeout {
            then(status)
            return
        }
        enqueueAfter(delayMs: Self.attPollIntervalMs) { provider in
            provider.waitForATT(elapsed: elapsed + Self.attPollIntervalMs, then: then)
        }
    }

    private func cachedIdFromStorage(consent: Consent) -> ID5Id? {
        if case .withId(let id, _, _, _) = self.cache.getEntry(consent: consent) {
            return id
        }
        return nil
    }

    private func deliverId(_ id: ID5Id, consent: Consent) {
        self.deliver(.id(id, consent))
        self.cache.markIdProvisioned(consent: consent)
    }

    private func enqueue(_ block: @escaping (DefaultID5IdProvider) -> Void) {
        workQueue.async { [weak self] in
            guard let self, !self.stopped else { return }
            block(self)
        }
    }

    private func enqueueAfter(delayMs: Int, _ block: @escaping (DefaultID5IdProvider) -> Void) {
        workQueue.asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
            guard let self, !self.stopped else { return }
            block(self)
        }
    }

    private func makeCancellableWorkItem(
        _ block: @escaping (DefaultID5IdProvider) -> Void
    ) -> DispatchWorkItem {
        DispatchWorkItem { [weak self] in
            guard let self, !self.stopped else { return }
            block(self)
        }
    }

}

extension DefaultID5IdProvider: RefreshGateListener {
    func onRefreshAllowed() {
        enqueue { $0.handleRefreshAllowed() }
    }

    func onRefreshBlocked() {
        enqueue { $0.handleRefreshBlocked() }
    }
}
