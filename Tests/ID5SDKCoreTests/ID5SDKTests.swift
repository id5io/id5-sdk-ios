import Testing
@testable import ID5SDKCore

@Suite("ID5SDK Tests")
struct ID5SDKTests {

    @Test("Version is set")
    func versionIsSet() {
        #expect(!ID5SDK.version.isEmpty)
    }
}
