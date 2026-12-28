# Changelog

## [Unreleased]
### Added
- `ID5SDKPrebidAdapter` library: `ID5Prebid.register(_:)` adds the EIDs of the ID5 ID to Prebid Mobile bid requests. Requires Prebid Mobile 3.5.0 or later and the `Prebid` package trait.

### Changed
- The package requires Swift tools 6.2 (Xcode 26 or later).

### Fixed
- Reading `recentId5Id` no longer waits for the SDK's work queue or writes to `UserDefaults` on the calling thread.
- `swift-crypto` and `swift-asn1` are no longer resolved into the dependency graph of apps on Apple platforms.

## [0.1.0] - 2026-12-10
### Added
- Initial release. See the [README](README.md) for the feature set and integration guide.
