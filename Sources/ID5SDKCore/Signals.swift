import Foundation
#if canImport(AdSupport)
import AdSupport
#endif
#if canImport(AppTrackingTransparency)
import AppTrackingTransparency
#endif
#if canImport(UIKit)
import UIKit
#endif

internal protocol SignalsProvider: Sendable {
    /// Device-scoped signals return `nil` unless `consent.canAccessDevice()` grants access.
    func currentIDFA(_ consent: Consent) -> String?
    func currentIDFV(_ consent: Consent) -> String?
    func attSignal(_ consent: Consent) -> Int?
    func currentAcceptLanguage() -> String?
    /// Resolves the User-Agent, waiting up to `timeoutMs` for asynchronous resolution and
    /// delivering the resolved value or the fallback on timeout.
    func resolveUA(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void)
}

internal struct SystemSignalsProvider: SignalsProvider {

    private let uaProvider: any UAProvider

    init(uaProvider: any UAProvider) {
        self.uaProvider = uaProvider
    }

    func currentIDFA(_ consent: Consent) -> String? {
        guard consent.canAccessDevice() else { return nil }
        #if canImport(AdSupport)
        return ASIdentifierManager.shared().advertisingIdentifier.uuidString
        #else
        return nil
        #endif
    }

    func currentIDFV(_ consent: Consent) -> String? {
        guard consent.canAccessDevice() else { return nil }
        #if canImport(UIKit)
        return UIDevice.current.identifierForVendor?.uuidString
        #else
        return nil
        #endif
    }

    func attSignal(_ consent: Consent) -> Int? {
        guard consent.canAccessDevice() else { return nil }
        #if canImport(AppTrackingTransparency)
        switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized:
            return 0
        case .denied, .restricted:
            return 1
        case .notDetermined:
            return nil
        @unknown default:
            return nil
        }
        #else
        return nil
        #endif
    }

    func currentAcceptLanguage() -> String? {
        return Self.formatAcceptLanguage(Locale.preferredLanguages)
    }

    func resolveUA(timeoutMs: Int, completion: @escaping @Sendable (String) -> Void) {
        uaProvider.resolve(timeoutMs: timeoutMs, completion: completion)
    }

    /// Formats an ordered list of BCP 47 language tags into a browser-style Accept-Language
    /// header value: first entry has no quality, subsequent entries decrement `q` by 0.1
    /// starting from 0.9. Entries that would receive `q < 0.1` are dropped.
    ///
    /// Example: `["de-DE", "de", "en-US", "en"]` → `"de-DE,de;q=0.9,en-US;q=0.8,en;q=0.7"`.
    ///
    /// Spec: RFC 7231 §5.3.1 (Quality Values) + §5.3.5 (Accept-Language); BCP 47 / RFC 5646
    /// for tag format. The "decrement-by-0.1 from 0.9" pattern is a browser convention
    /// (Safari-style), not normative — RFC only mandates that `q ∈ [0, 1]` expresses
    /// relative preference. We match the example shown in ID5 backend docs.
    internal static func formatAcceptLanguage(_ preferences: [String]) -> String? {
        guard !preferences.isEmpty else { return nil }
        var parts: [String] = []
        for (index, lang) in preferences.enumerated() {
            if index == 0 {
                parts.append(lang)
                continue
            }
            // Use integer tenths to avoid floating-point drift on 1.0 - 9*0.1 ≠ 0.1.
            let qTenths = 10 - index
            if qTenths < 1 { break }
            parts.append("\(lang);q=0.\(qTenths)")
        }
        return parts.joined(separator: ",")
    }
}

/// SHA-256 hex of a normalised personal identifier (email or phone) passed to the SDK on
/// ``PartnerConfig``.
///
/// Construct from a raw value via ``fromEmail(_:)`` / ``fromPhone(_:)`` (the SDK applies the
/// canonical normalisation, then hashes), or from an already-hashed value via
/// ``init(hash:)`` (validates the 64-character hex format and lower-cases it).
///
/// Normalisation rules (matched by the ID5 server):
/// - **Email**: trimmed, lowercased; for Gmail / Googlemail addresses the local part has
///   `+...` suffixes stripped and dots removed.
/// - **Phone**: trimmed, all non-digit characters removed, a leading `+` preserved.
/// - **Pre-hashed hex** (``init(hash:)``): lower-cased so the value is canonical.
public struct HashedSignal: Sendable {
    private static let logger = LoggerFactory.getLogger(category: "HashedSignal")
    private static let minPhoneDigits = 5
    private static let emailRegex: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#)
    }()

    /// The 64-character lowercase hex SHA-256 digest sent on the wire.
    public let value: String

    /// Wraps an already-hashed value.
    ///
    /// - Parameter value: 64-character hex string (any case; stored lower-cased). Anything else returns `nil`.
    public init?(hash value: String) {
        guard value.count == 64, value.allSatisfy({ $0.isHexDigit }) else {
            Self.logger.warn("HashedSignal(hash:) rejected: not a 64-char hex string (length: \(value.count))")
            return nil
        }
        // Lower-case the hex to keep the value canonical.
        self.value = value.lowercased()
    }

    /// Normalises and hashes an email address. Returns `nil` when `raw` does not pass the
    /// minimal validity check (`<local>@<domain>.<tld>` with no whitespace).
    public static func fromEmail(_ raw: String) -> HashedSignal? {
        var emailNormalized = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let range = NSRange(emailNormalized.startIndex..., in: emailNormalized)
        guard Self.emailRegex.firstMatch(in: emailNormalized, range: range) != nil else {
            return nil
        }

        if isGmail(emailNormalized) {
            guard let atIndex = emailNormalized.firstIndex(of: "@") else { return nil }
            var local = String(emailNormalized[..<atIndex])
            let domain = String(emailNormalized[emailNormalized.index(after: atIndex)...])
            if let plusIndex = local.firstIndex(of: "+") {
                local = String(local[..<plusIndex])
            }
            local = local.replacingOccurrences(of: ".", with: "")
            emailNormalized = local + "@" + domain
        }
        return .init(hash: sha256(emailNormalized))
    }

    /// Normalises and hashes a phone number, preserving an optional leading `+`. Returns
    /// `nil` when `raw` contains any letter or has fewer than 5 digits after normalisation.
    public static func fromPhone(_ raw: String) -> HashedSignal? {
        let phoneTrimmed = raw.trimmingCharacters(in: .whitespaces)
        var digits = ""
        for ch in phoneTrimmed {
            if ch.isLetter {
                return nil
            }
            if ch.isNumber {
                digits.append(ch)
            }
        }
        guard digits.count >= Self.minPhoneDigits else {
            return nil
        }
        let phoneNormalized = phoneTrimmed.hasPrefix("+") ? "+" + digits : digits
        return .init(hash: sha256(phoneNormalized))
    }

    private static func isGmail(_ email: String) -> Bool {
        return email.hasSuffix("@gmail.com") || email.hasSuffix("@googlemail.com")
    }

    private static func sha256(_ text: String) -> String {
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
