# ID5 Mobile SDK iOS

## Modules

| Module | Description |
|---|---|
| `ID5SDKCore` | Core SDK — ID fetching, consent, cache, signals |
| `ID5SDKPrebidAdapter` | Bridges ID5 EIDs into Prebid Mobile bid requests; Prebid code is behind the `Prebid` package trait (iOS only) |
| `IntegrationTests` | Integration tests |
| `SampleApp` | Demo iOS app (xcodegen, not published) |

## Rules

- Read files before editing. Grep all callers before modifying a function.
- No external dependencies in `ID5SDKCore` — pure Apple SDK only.
- When explaining Swift or iOS concepts, use analogies from the Java ecosystem (Gradle/Maven, JVM, Android).
- When editing this file, use the shortest form that fully expresses the rule.
- Tests: reuse existing helpers (mocks, fakes, listeners). Adapt them backward-compatibly via parameters/extra methods rather than spawning a new helper alongside.
- SampleApp: sources of truth are `SampleApp/project.yml` (xcodegen) + `SampleApp/Podfile` (CocoaPods for `InMobiCMP`). Build: `cd SampleApp && xcodegen generate && pod install`, then open `SampleApp.xcworkspace` (not `.xcodeproj`). `pod install` must follow every `xcodegen generate` — CocoaPods integration is wiped on regeneration.

## Build & Test

- Build: `swift build`
- Run all tests: `swift test`
- Run unit tests only: `swift test --filter "ID5SDKCoreTests|ID5SDKPrebidAdapterTests"`
- Run integration tests: `swift test --filter "IntegrationTests"`
- Run adapter tests against Prebid Mobile (iOS simulator): `ID5_SDK_PREBID_TRAIT=1 xcodebuild test -scheme ID5SDK-Package -destination 'platform=iOS Simulator,name=<device>' -only-testing:ID5SDKPrebidAdapterTests`
- Lint: `swiftlint lint --strict`
- Lint auto-fix: `swiftlint lint --fix`
- Reproduce CI locally (Docker, mirrors `.gitlab-ci.yml`): `make -C ci ci` (full pipeline) or `make -C ci unit-filter FILTER=<pattern>` for a single test. See `ci/README.md`.
