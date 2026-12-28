# Changelog

## [Unreleased]
### Fixed
- Reading `recentId5Id` no longer waits for the SDK's work queue or writes to `UserDefaults` on the calling thread.
- `swift-crypto` and `swift-asn1` are no longer resolved into the dependency graph of apps on Apple platforms.

## [0.1.0] - 2026-12-10
### Added
- Initial release. See the [README](README.md) for the feature set and integration guide.
