import Foundation
@testable import ID5SDKCore

/// Constant signals provider for tests. Returns fixed values for every signal.
struct ConstantSignalsProvider: SignalsProvider {
    let idfa: String?
    let idfv: String?
    let att: Int?
    let acceptLanguage: String?
    let resolvedUAValue: String?
    let fallbackUAValue: String

    init(
        idfa: String? = nil,
        idfv: String? = nil,
        att: Int? = nil,
        acceptLanguage: String? = nil,
        resolvedUA: String? = "ID5*test-ua",
        fallbackUA: String = "ID5*test-fallback-ua"
    ) {
        self.idfa = idfa
        self.idfv = idfv
        self.att = att
        self.acceptLanguage = acceptLanguage
        self.resolvedUAValue = resolvedUA
        self.fallbackUAValue = fallbackUA
    }

    func currentIDFA(_ consent: Consent) -> String? { idfa }
    func currentIDFV(_ consent: Consent) -> String? { idfv }
    func attSignal(_ consent: Consent) -> Int? { att }
    func currentAcceptLanguage() -> String? { acceptLanguage }
    func resolveUA(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void) {
        completion(resolvedUAValue ?? fallbackUAValue)
    }
}

/// Constant User-Agent provider for tests.
struct ConstantUAProvider: UAProvider {
    let resolved: String?
    let fallback: String

    init(resolved: String? = nil, fallback: String = "ID5*test-fallback-ua") {
        self.resolved = resolved
        self.fallback = fallback
    }

    func resolve(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void) {
        completion(resolved ?? fallback)
    }
}
