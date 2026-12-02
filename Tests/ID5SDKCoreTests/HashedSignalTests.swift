import Testing
@testable import ID5SDKCore

@Suite("HashedSignalTests")
struct HashedSignalTests {

    @Test("hashed email — Gmail normalizes dots and +tag",
          arguments: [
            ("jane.smith@gmail.com", "9a0f2978ccf8af196d24f627062a2d4054c9da92e9d998a514bda4a01a3cfec7"),
            ("janesmith@gmail.com", "9a0f2978ccf8af196d24f627062a2d4054c9da92e9d998a514bda4a01a3cfec7"),
            ("janesmith+test@gmail.com", "9a0f2978ccf8af196d24f627062a2d4054c9da92e9d998a514bda4a01a3cfec7"),
            ("jane.smith+test@gmail.com", "9a0f2978ccf8af196d24f627062a2d4054c9da92e9d998a514bda4a01a3cfec7"),
            ("  Jane.Smith+test@Gmail.COM  ", "9a0f2978ccf8af196d24f627062a2d4054c9da92e9d998a514bda4a01a3cfec7"),
          ])
    func hashedEmailGmail(input: String, expectedHash: String) {
        #expect(HashedSignal.fromEmail(input)?.value == expectedHash)
    }

    @Test("hashed email — non-Gmail only trims and lowercases",
          arguments: [
            ("jane.smith@example.com", "f2d1f1c853fd1f4be1eb5060eaae93066c877d069473795e31db5e70c4880859"),
            ("Jane.Smith@Example.COM", "f2d1f1c853fd1f4be1eb5060eaae93066c877d069473795e31db5e70c4880859"),
            ("jane+tag@example.com", "74f64679df13ee148a72c00875eafec96964669b67b8af68f82ed8694c60c022"),
          ])
    func hashedEmailNonGmail(input: String, expectedHash: String) {
        #expect(HashedSignal.fromEmail(input)?.value == expectedHash)
    }

    @Test("fromEmail returns nil for invalid input",
          arguments: [
            "",           // empty
            "a",          // too short
            "ab",         // too short
            "abc",        // no @
            "a@",         // only 2 meaningful chars
          ])
    func fromEmailInvalid(input: String) {
        #expect(HashedSignal.fromEmail(input) == nil)
    }

    @Test("fromPhone — produces stable cross-platform hash")
    func fromPhone_producesStableCrossPlatformHash() {
        #expect(
            HashedSignal.fromPhone("+12223334444")?.value
                == "52383c27bcb71a04576627c34ebb6ac1dab2c7850f91db91a1745ce8d8479e97"
        )
    }

    @Test("fromPhone — strips formatting and preserves leading +",
          arguments: [
            "+12223334444",
            "+1 (222) 333-4444",
            "+1 222 333 4444",
            "+1-222-333-4444",
          ])
    func fromPhone_stripsFormattingAndPreservesLeadingPlus(input: String) {
        let canonicalHash = "52383c27bcb71a04576627c34ebb6ac1dab2c7850f91db91a1745ce8d8479e97"
        #expect(HashedSignal.fromPhone(input)?.value == canonicalHash)
        #expect(HashedSignal.fromPhone("12223334444")?.value != canonicalHash)
    }

    @Test("fromPhone — different numbers produce different hashes")
    func fromPhone_differentNumbers_produceDifferentHashes() {
        let first = HashedSignal.fromPhone("+12223334444")?.value
        let second = HashedSignal.fromPhone("+12223334445")?.value
        #expect(first != nil)
        #expect(second != nil)
        #expect(first != second)
    }

    @Test("fromPhone — invalid input returns nil",
          arguments: [
            "",
            "   ",
            "()-+ ",
            "1234",
            "+123",
            "1-800-FLOWERS",
            "no-digits-here",
            "+1 (222) 333-FOUR",
            "12345abc",
          ])
    func fromPhone_invalidInput_returnsNil(input: String) {
        #expect(HashedSignal.fromPhone(input) == nil)
    }

    @Test("init?(hash:) preserves valid 64-char hex digest")
    func preHashedValid() {
        let hash = String(repeating: "a", count: 64)
        #expect(HashedSignal(hash: hash)?.value == hash)
    }

    @Test("init?(hash:) lower-cases uppercase hex")
    func preHashedUppercaseNormalized() {
        let upper = String(repeating: "A", count: 64)
        #expect(HashedSignal(hash: upper)?.value == upper.lowercased())
    }

    @Test("init?(hash:) rejects invalid input",
          arguments: [
            "",                                  // empty
            "abc123",                            // too short
            String(repeating: "a", count: 63),   // off-by-one short
            String(repeating: "a", count: 65),   // off-by-one long
            String(repeating: "z", count: 64)    // wrong charset
          ])
    func preHashedInvalid(input: String) {
        #expect(HashedSignal(hash: input) == nil)
    }
}
