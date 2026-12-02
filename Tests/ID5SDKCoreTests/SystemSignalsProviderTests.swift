import Testing
import Foundation
@testable import ID5SDKCore

@Suite("SystemSignalsProvider — Accept-Language formatting")
struct SystemSignalsProviderAcceptLanguageTests {

    @Test("empty preferences → nil")
    func emptyReturnsNil() {
        #expect(SystemSignalsProvider.formatAcceptLanguage([]) == nil)
    }

    @Test("single preference → bare tag (no quality)")
    func singleEntryNoQuality() {
        #expect(SystemSignalsProvider.formatAcceptLanguage(["en-US"]) == "en-US")
    }

    @Test("multiple preferences → quality decrements by 0.1 from 0.9")
    func multipleEntriesDecrementQuality() {
        let result = SystemSignalsProvider.formatAcceptLanguage(["de-DE", "de", "en-US", "en"])
        #expect(result == "de-DE,de;q=0.9,en-US;q=0.8,en;q=0.7")
    }

    @Test("two preferences → first bare, second q=0.9")
    func twoEntries() {
        #expect(SystemSignalsProvider.formatAcceptLanguage(["en-US", "en"]) == "en-US,en;q=0.9")
    }

    @Test("preferences capped: entries that would receive q < 0.1 are dropped")
    func dropEntriesBelowMinQuality() {
        // 12 entries: first bare, then q=0.9, 0.8, ..., 0.1 (entries 1-9), then drop.
        let langs = (1...12).map { "lang\($0)" }
        let result = try? #require(SystemSignalsProvider.formatAcceptLanguage(langs))
        let parts = (result ?? "").split(separator: ",")
        // first entry + 9 q-valued entries = 10 parts
        #expect(parts.count == 10)
        #expect(parts.first == "lang1")
        #expect(parts.last == "lang10;q=0.1")
    }
}

@Suite("SystemSignalsProvider — device-access consent gate")
struct SystemSignalsProviderConsentGateTests {

    private let provider = SystemSignalsProvider(uaProvider: ConstantUAProvider())

    // GDPR applies without Purpose 1 / ID5 vendor consent -> canAccessDevice() == false.
    private let deniedConsent = Consent.ofRaw(gdprApplies: true, tcfConsentString: "CO-consent")

    @Test("IDFA is nil when consent denies device access")
    func idfaGated() {
        #expect(provider.currentIDFA(deniedConsent) == nil)
    }

    @Test("IDFV is nil when consent denies device access")
    func idfvGated() {
        #expect(provider.currentIDFV(deniedConsent) == nil)
    }

    @Test("ATT signal is nil when consent denies device access")
    func attGated() {
        #expect(provider.attSignal(deniedConsent) == nil)
    }
}
